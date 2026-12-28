#include "Realtime.h"
#include <mach/mach_time.h>
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#define RING (1u << 18)   // more than 1 s at 192 kHz
#define MASK (RING - 1)

typedef struct {
    _Atomic float targetGain;
    _Atomic int targetDelay;
    int lb, lc, rb, rc;
    float gain;
    _Atomic bool chime;           // requested
    uint32_t chimeLeft;           // frames still to play
    int delay, nextDelay, fade;   // fade > 0: crossfading from delay to nextDelay
} Output;

struct RTMixer {
    double rate, ticksToMs, expected;
    int count, fadeFrames;
    float gainStep;
    bool started;
    uint64_t write, lastHost;
    float *ring;
    Output outputs[RT_MAX_OUTPUTS];
    _Atomic uint64_t callbacks, jumps, badLayout;
    _Atomic float tapPeak, maxGap, maxWork;
    _Atomic bool click;
    float input;          // 1: the captured sound, 0: clicks
    uint32_t clickPhase;  // frames since the last click
};

static inline void keep_max(_Atomic float *slot, float v) {
    float old = atomic_load_explicit(slot, memory_order_relaxed);
    while (v > old && !atomic_compare_exchange_weak_explicit(slot, &old, v, memory_order_relaxed, memory_order_relaxed)) {}
}
static inline void count_one(_Atomic uint64_t *slot) { atomic_fetch_add_explicit(slot, 1, memory_order_relaxed); }
static inline float safe(float v) { return isfinite(v) ? fminf(fmaxf(v, -1), 1) : 0; }

RTMixer *rt_create(double rate, int count) {
    if (count < 1 || count > RT_MAX_OUTPUTS || !(rate >= 8000 && rate <= 192000)) return NULL;
    RTMixer *m = calloc(1, sizeof *m);
    if (!m) return NULL;
    m->ring = calloc((size_t)RING * 2, sizeof(float));
    if (!m->ring) { free(m); return NULL; }
    mach_timebase_info_data_t tb;
    mach_timebase_info(&tb);
    m->ticksToMs = (double)tb.numer / tb.denom / 1e6;
    m->rate = rate;
    m->count = count;
    m->gainStep = (float)(1.0 / (0.5 * rate));
    m->fadeFrames = (int)(0.02 * rate);
    m->input = 1;
    for (int i = 0; i < RT_MAX_OUTPUTS; i++) m->outputs[i].lb = m->outputs[i].rb = -1;
    return m;
}
void rt_destroy(RTMixer *m) { free(m->ring); free(m); }

void rt_map(RTMixer *m, int o, int lb, int lc, int rb, int rc) {
    if (o < 0 || o >= m->count) return;
    Output *d = &m->outputs[o];
    d->lb = lb; d->lc = lc; d->rb = rb; d->rc = rc;
}
void rt_set_gain(RTMixer *m, int o, float g) {
    if (o >= 0 && o < m->count) atomic_store(&m->outputs[o].targetGain, g > 0 ? fminf(g, 1) : 0);
}
void rt_set_delay_ms(RTMixer *m, int o, float ms) {
    if (o >= 0 && o < m->count) atomic_store(&m->outputs[o].targetDelay, ms > 0 ? (int)(fminf(ms, 1000) * m->rate / 1000) : 0);
}
void rt_set_click(RTMixer *m, bool on) { atomic_store(&m->click, on); }
void rt_chime(RTMixer *m, int o) { if (o >= 0 && o < m->count) atomic_store(&m->outputs[o].chime, true); }
void rt_read_stats(RTMixer *m, RTStats *s) {
    s->callbacks = atomic_load(&m->callbacks);
    s->jumps = atomic_load(&m->jumps);
    s->badLayout = atomic_load(&m->badLayout);
    s->tapPeak = atomic_exchange(&m->tapPeak, 0);
    s->maxGapMs = atomic_exchange(&m->maxGap, 0);
    s->maxWorkMs = atomic_exchange(&m->maxWork, 0);
}

/// A short, soft tick: sharp enough to compare two speakers, never louder than -12 dBFS.
static inline float tick(RTMixer *m) {
    float t = (float)m->clickPhase / (float)m->rate;
    if (++m->clickPhase >= (uint32_t)m->rate) m->clickPhase = 0;
    return t < 0.03f ? 0.25f * sinf(2 * (float)M_PI * 1500 * t) * expf(-t * 200) : 0;
}

#define CHIME_WAIT 0.5f      // a new output needs this long to reach its gain
#define CHIME_SECONDS 1.6f
/// Two rising notes, never louder than -12 dBFS together. t: seconds since the request.
static inline float chime(float t) {
    float v = 0;
    const float start[2] = {CHIME_WAIT, CHIME_WAIT + 0.16f}, pitch[2] = {784, 1175};
    for (int i = 0; i < 2; i++) {
        float s = t - start[i];
        if (s > 0) v += 0.14f * sinf(2 * (float)M_PI * pitch[i] * s) * fminf(s / 0.008f, 1) * expf(-s * 7);
    }
    return v * fminf((CHIME_SECONDS - t) / 0.05f, 1);
}

static float *channel(AudioBufferList *out, int b, int c, UInt32 frames, UInt32 *stride) {
    if (b < 0 || (UInt32)b >= out->mNumberBuffers) return NULL;
    AudioBuffer *buf = &out->mBuffers[b];
    if (!buf->mData || (UInt32)c >= buf->mNumberChannels || buf->mDataByteSize < frames * buf->mNumberChannels * sizeof(float)) return NULL;
    *stride = buf->mNumberChannels;
    return (float *)buf->mData + c;
}

OSStatus rt_ioproc(AudioObjectID device, const AudioTimeStamp *now, const AudioBufferList *in,
                   const AudioTimeStamp *inTime, AudioBufferList *out, const AudioTimeStamp *outTime, void *context) {
    (void)device; (void)now; (void)outTime;
    RTMixer *m = context;
    uint64_t t0 = mach_absolute_time();
    if (m->lastHost) keep_max(&m->maxGap, (float)((double)(t0 - m->lastHost) * m->ticksToMs));
    m->lastHost = t0;
    count_one(&m->callbacks);
    for (UInt32 b = 0; b < out->mNumberBuffers; b++)
        if (out->mBuffers[b].mData) memset(out->mBuffers[b].mData, 0, out->mBuffers[b].mDataByteSize);

    if (in->mNumberBuffers != 1 || !in->mBuffers[0].mData || in->mBuffers[0].mNumberChannels != 2) { count_one(&m->badLayout); return noErr; }
    const float *src = in->mBuffers[0].mData;
    UInt32 n = in->mBuffers[0].mDataByteSize / (2 * sizeof(float));
    if (n > RING / 4) { count_one(&m->badLayout); return noErr; }

    if (inTime->mFlags & kAudioTimeStampSampleTimeValid) {
        if (m->started && fabs(inTime->mSampleTime - m->expected) > 0.5) count_one(&m->jumps);
        m->expected = inTime->mSampleTime + n;
        m->started = true;
    }

    bool click = atomic_load_explicit(&m->click, memory_order_relaxed);
    float inputStep = 1.0f / (float)m->fadeFrames;
    float peak = 0;
    for (UInt32 i = 0; i < n; i++) {
        uint64_t w = ((m->write + i) & MASK) * 2;
        float l = safe(src[2 * i]), r = safe(src[2 * i + 1]);
        peak = fmaxf(peak, fmaxf(fabsf(l), fabsf(r)));
        if (click || m->input < 1) {
            if (m->input == 1) m->clickPhase = (uint32_t)(m->rate * 0.7);   // first one after 0.3 s
            m->input = click ? fmaxf(m->input - inputStep, 0) : fminf(m->input + inputStep, 1);
            float c = tick(m) * (1 - m->input);
            l = l * m->input + c; r = r * m->input + c;
        }
        m->ring[w] = l; m->ring[w + 1] = r;
    }
    keep_max(&m->tapPeak, peak);

    for (int o = 0; o < m->count; o++) {
        Output *d = &m->outputs[o];
        UInt32 ls = 0, rs = 0;
        float *left = channel(out, d->lb, d->lc, n, &ls);
        float *right = d->rb < 0 ? NULL : channel(out, d->rb, d->rc, n, &rs);
        if (!left || (d->rb >= 0 && !right)) { count_one(&m->badLayout); continue; }
        float target = atomic_load_explicit(&d->targetGain, memory_order_relaxed);
        int want = atomic_load_explicit(&d->targetDelay, memory_order_relaxed);
        uint32_t chimeFrames = (uint32_t)(CHIME_SECONDS * m->rate);
        if (atomic_exchange_explicit(&d->chime, false, memory_order_relaxed)) d->chimeLeft = chimeFrames;
        for (UInt32 i = 0; i < n; i++) {
            if (d->fade == 0 && want != d->delay) { d->nextDelay = want; d->fade = m->fadeFrames; }
            uint64_t a = ((m->write + i - (uint64_t)d->delay) & MASK) * 2;
            float l = m->ring[a], r = m->ring[a + 1];
            if (d->fade > 0) {
                uint64_t b = ((m->write + i - (uint64_t)d->nextDelay) & MASK) * 2;
                float k = (float)d->fade / (float)m->fadeFrames;
                l = l * k + m->ring[b] * (1 - k);
                r = r * k + m->ring[b + 1] * (1 - k);
                if (--d->fade == 0) d->delay = d->nextDelay;
            }
            if (d->chimeLeft > 0) {
                float c = chime((float)(chimeFrames - d->chimeLeft--) / (float)m->rate);
                l = safe(l + c); r = safe(r + c);
            }
            if (d->gain < target) d->gain = fminf(target, d->gain + m->gainStep);
            else if (d->gain > target) d->gain = fmaxf(target, d->gain - m->gainStep);
            if (right) { left[i * ls] = l * d->gain; right[i * rs] = r * d->gain; }
            else left[i * ls] = (l + r) * 0.5f * d->gain;
        }
    }
    m->write += n;
    keep_max(&m->maxWork, (float)((double)(mach_absolute_time() - t0) * m->ticksToMs));
    return noErr;
}
