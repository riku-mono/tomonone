// The audio callback. Everything here may run on the real-time thread:
// no allocation, no locks, no logging, no Swift runtime.
#pragma once
#include <CoreAudio/CoreAudio.h>
#include <stdbool.h>

#define RT_MAX_OUTPUTS 16

typedef struct RTMixer RTMixer;

typedef struct {
    uint64_t callbacks, jumps, badLayout;  // cumulative
    float tapPeak, maxGapMs, maxWorkMs;    // since the previous read
} RTStats;

// Normal thread. Every output starts silent and ramps to its gain in 0.5 s.
RTMixer *_Nullable rt_create(double sampleRate, int outputCount);
void rt_destroy(RTMixer *_Nonnull);
// Where an output's channels are: buffer index and channel inside it. A negative right buffer means mono.
void rt_map(RTMixer *_Nonnull, int output, int leftBuffer, int leftChannel, int rightBuffer, int rightChannel);

// Any thread.
void rt_set_gain(RTMixer *_Nonnull, int output, float gain);        // 0...1; anything else becomes 0 or 1
void rt_set_delay_ms(RTMixer *_Nonnull, int output, float ms);      // 0...1000, crossfaded
void rt_set_click(RTMixer *_Nonnull, bool on);                       // a click every second instead of the input
void rt_chime(RTMixer *_Nonnull, int output);                         // two soft notes from this output only, at its gain
void rt_read_stats(RTMixer *_Nonnull, RTStats *_Nonnull);

// The IOProc. Expects one interleaved stereo float input: the tap.
OSStatus rt_ioproc(AudioObjectID, const AudioTimeStamp *_Nonnull, const AudioBufferList *_Nonnull,
                   const AudioTimeStamp *_Nonnull, AudioBufferList *_Nonnull,
                   const AudioTimeStamp *_Nonnull, void *_Nullable);
