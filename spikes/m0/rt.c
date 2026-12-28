#include "rt.h"
#include <math.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <mach/mach_time.h>

#define RING (1u << 18)          // > 1 s at 192 kHz
#define MASK (RING - 1)

typedef struct {
    _Atomic float targetGain;
    _Atomic int   targetDelay;   // frames
    _Atomic float peak;
    int buffer, channel;
    float gain;
    int delay, nextDelay, fade;  // fade > 0: crossfading delay -> nextDelay
} Out;

struct RTCore {
    double rate, ticksToMs;
    int tapIndex, outCount, fadeFrames;
    float gainStep;
    _Atomic bool silent;
    Out outs[RT_MAX_OUTS];
    float *ring;                 // interleaved stereo
    uint64_t write;
    bool started;
    double expectedSampleTime;
    uint64_t lastHost;
    float toneCoef, x1, x2;
    _Atomic uint64_t callbacks, frames, jumps, badLayout;
    _Atomic double sumSq;
    _Atomic float tapPeak, residual, maxGap, maxWork;
};

static inline void keep_max(_Atomic float *slot, float v) {
    float old = atomic_load_explicit(slot, memory_order_relaxed);
    while (v > old && !atomic_compare_exchange_weak_explicit(slot, &old, v, memory_order_relaxed, memory_order_relaxed)) {}
}

RTCore *rt_create(double rate, int tapIndex, int outCount, double toneHz) {
    if (outCount < 0 || outCount > RT_MAX_OUTS || rate < 8000 || rate > 192000) return NULL;
    RTCore *c = calloc(1, sizeof *c);
    if (!c) return NULL;
    c->ring = calloc(RING * 2, sizeof(float));
    if (!c->ring) { free(c); return NULL; }
    mach_timebase_info_data_t tb; mach_timebase_info(&tb);
    c->ticksToMs = (double)tb.numer / tb.denom / 1e6;
    c->rate = rate; c->tapIndex = tapIndex; c->outCount = outCount;
    c->gainStep = (float)(1.0 / (0.5 * rate));       // full scale in 0.5 s
    c->fadeFrames = (int)(0.02 * rate);
    c->toneCoef = toneHz > 0 ? (float)(2 * cos(2 * M_PI * toneHz / rate)) : 0;
    atomic_store(&c->silent, true);
    for (int i = 0; i < RT_MAX_OUTS; i++) c->outs[i].buffer = -1;
    return c;
}
void rt_destroy(RTCore *c) { free(c->ring); free(c); }
void rt_map_output(RTCore *c, int o, int b, int ch) { if (o >= 0 && o < c->outCount) { c->outs[o].buffer = b; c->outs[o].channel = ch; } }
void rt_set_gain(RTCore *c, int o, float g) { if (o >= 0 && o < c->outCount) atomic_store(&c->outs[o].targetGain, g > 0 ? fminf(g, 1) : 0); }
void rt_set_delay_ms(RTCore *c, int o, float ms) { if (o >= 0 && o < c->outCount) atomic_store(&c->outs[o].targetDelay, (int)(fminf(fmaxf(ms, 0), 1000) * c->rate / 1000)); }
void rt_set_silent(RTCore *c, bool s) { atomic_store(&c->silent, s); }

void rt_read_stats(RTCore *c, RTStats *s) {
    s->callbacks = atomic_load(&c->callbacks); s->frames = atomic_load(&c->frames);
    s->sampleTimeJumps = atomic_load(&c->jumps); s->badLayout = atomic_load(&c->badLayout);
    s->tapSumSquares = atomic_load(&c->sumSq);
    s->tapPeak = atomic_exchange(&c->tapPeak, 0); s->toneResidual = atomic_exchange(&c->residual, 0);
    s->maxGapMs = atomic_exchange(&c->maxGap, 0); s->maxWorkMs = atomic_exchange(&c->maxWork, 0);
    for (int i = 0; i < RT_MAX_OUTS; i++) s->outPeak[i] = atomic_exchange(&c->outs[i].peak, 0);
}

OSStatus rt_ioproc(AudioObjectID dev, const AudioTimeStamp *now, const AudioBufferList *in,
                   const AudioTimeStamp *inTime, AudioBufferList *out, const AudioTimeStamp *outTime, void *ctx) {
    RTCore *c = ctx;
    uint64_t t0 = mach_absolute_time();
    if (c->lastHost) keep_max(&c->maxGap, (float)((t0 - c->lastHost) * c->ticksToMs));
    c->lastHost = t0;
    for (UInt32 b = 0; b < out->mNumberBuffers; b++) if (out->mBuffers[b].mData) memset(out->mBuffers[b].mData, 0, out->mBuffers[b].mDataByteSize);
    atomic_fetch_add_explicit(&c->callbacks, 1, memory_order_relaxed);

    if (c->tapIndex < 0 || (UInt32)c->tapIndex >= in->mNumberBuffers || !in->mBuffers[c->tapIndex].mData || in->mBuffers[c->tapIndex].mNumberChannels != 2) {
        atomic_fetch_add_explicit(&c->badLayout, 1, memory_order_relaxed);
        return noErr;
    }
    const float *src = in->mBuffers[c->tapIndex].mData;
    UInt32 n = in->mBuffers[c->tapIndex].mDataByteSize / (2 * sizeof(float));
    if (n > RING / 4) { atomic_fetch_add_explicit(&c->badLayout, 1, memory_order_relaxed); return noErr; }

    if (inTime->mFlags & kAudioTimeStampSampleTimeValid) {
        if (c->started && fabs(inTime->mSampleTime - c->expectedSampleTime) > 0.5) atomic_fetch_add_explicit(&c->jumps, 1, memory_order_relaxed);
        c->expectedSampleTime = inTime->mSampleTime + n; c->started = true;
    }

    float peak = 0, resid = 0; double sum = 0;
    for (UInt32 i = 0; i < n; i++) {
        float l = src[2*i], r = src[2*i+1];
        uint64_t w = ((c->write + i) & MASK) * 2;
        c->ring[w] = l; c->ring[w+1] = r;
        peak = fmaxf(peak, fmaxf(fabsf(l), fabsf(r)));
        sum += (double)l*l + (double)r*r;
        if (c->toneCoef != 0) resid = fmaxf(resid, fabsf(l - c->toneCoef * c->x1 + c->x2));
        c->x2 = c->x1; c->x1 = l;
    }
    keep_max(&c->tapPeak, peak); keep_max(&c->residual, resid);
    atomic_store_explicit(&c->sumSq, atomic_load_explicit(&c->sumSq, memory_order_relaxed) + sum, memory_order_relaxed);

    bool silent = atomic_load_explicit(&c->silent, memory_order_relaxed);
    for (int o = 0; o < c->outCount; o++) {
        Out *d = &c->outs[o];
        if (d->buffer < 0 || (UInt32)d->buffer >= out->mNumberBuffers) continue;
        AudioBuffer *ob = &out->mBuffers[d->buffer];
        float *dst = ob->mData; UInt32 ch = ob->mNumberChannels;
        if (!dst || (UInt32)d->channel + 2 > ch || ob->mDataByteSize < n * ch * sizeof(float)) { atomic_fetch_add_explicit(&c->badLayout, 1, memory_order_relaxed); continue; }
        float target = silent ? 0 : atomic_load_explicit(&d->targetGain, memory_order_relaxed);
        int want = atomic_load_explicit(&d->targetDelay, memory_order_relaxed);
        float opk = 0;
        for (UInt32 i = 0; i < n; i++) {
            if (d->fade == 0 && want != d->delay) { d->nextDelay = want; d->fade = c->fadeFrames; }
            uint64_t a = ((c->write + i - (uint64_t)d->delay) & MASK) * 2;
            float l = c->ring[a], r = c->ring[a+1];
            if (d->fade > 0) {
                uint64_t b = ((c->write + i - (uint64_t)d->nextDelay) & MASK) * 2;
                float m = (float)d->fade / c->fadeFrames;
                l = l * m + c->ring[b] * (1 - m); r = r * m + c->ring[b+1] * (1 - m);
                if (--d->fade == 0) d->delay = d->nextDelay;
            }
            if (d->gain < target) d->gain = fminf(target, d->gain + c->gainStep);
            else if (d->gain > target) d->gain = fmaxf(target, d->gain - c->gainStep);
            l *= d->gain; r *= d->gain;
            dst[i*ch + d->channel] = l; dst[i*ch + d->channel + 1] = r;
            opk = fmaxf(opk, fmaxf(fabsf(l), fabsf(r)));
        }
        keep_max(&d->peak, opk);
    }
    c->write += n;
    atomic_fetch_add_explicit(&c->frames, n, memory_order_relaxed);
    keep_max(&c->maxWork, (float)((mach_absolute_time() - t0) * c->ticksToMs));
    return noErr;
}
