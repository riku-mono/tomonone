// Real-time core for the M0 probe. Everything called from the IOProc lives in C:
// no allocation, no locks, no logging, no Swift runtime.
#pragma once
#include <CoreAudio/CoreAudio.h>

#define RT_MAX_OUTS 8

typedef struct RTCore RTCore;

typedef struct {
    uint64_t callbacks, frames;
    uint64_t sampleTimeJumps;   // input sample time was not contiguous
    uint64_t badLayout;         // a buffer did not have the expected shape
    double   tapSumSquares;     // cumulative, both channels
    float    tapPeak;           // since the previous read
    float    outPeak[RT_MAX_OUTS];
    float    toneResidual;      // since the previous read; spikes when a sine is broken
    double   maxGapMs;          // longest host-time gap between callbacks since the previous read
    double   maxWorkMs;         // longest time spent in the callback since the previous read
} RTStats;

// Allocates everything up front. Call from a normal thread.
RTCore *_Nullable rt_create(double sampleRate, int tapBufferIndex, int outCount, double toneHz);
void rt_destroy(RTCore *_Nonnull);

// outBuffer: index in the output AudioBufferList, firstChannel: channel offset inside it.
void rt_map_output(RTCore *_Nonnull, int out, int outBuffer, int firstChannel);
void rt_set_gain(RTCore *_Nonnull, int out, float gain);      // clamped to 0...1, ramps from 0
void rt_set_delay_ms(RTCore *_Nonnull, int out, float ms);    // clamped to 0...1000, crossfaded
void rt_set_silent(RTCore *_Nonnull, bool silent);            // write zeros whatever the gains are
void rt_read_stats(RTCore *_Nonnull, RTStats *_Nonnull);

OSStatus rt_ioproc(AudioObjectID, const AudioTimeStamp *_Nonnull, const AudioBufferList *_Nonnull,
                   const AudioTimeStamp *_Nonnull, AudioBufferList *_Nonnull,
                   const AudioTimeStamp *_Nonnull, void *_Nullable);
