// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

#pragma once

#include <math.h>
#include <stdbool.h>
#include <stdint.h>

#include "TimelineMappingC.h"

// What a hosted Audio Unit is told about the host transport, computed on the render thread.
//
// An AU calls the host's musical context and transport state blocks from inside its own render,
// so everything they run is on the render thread, under that buffer's deadline. Code there must
// not allocate, free, lock, or call anything that might. This is C, not Swift, because Swift can
// do all of those implicitly: a retain or release (the last release frees), a growing array, an
// existential box, a lazy or global initializer, an exclusivity check. Correct Swift stays correct
// only by review. In C, nothing here allocates or synchronizes unless it is written out.
//
// Everything is `static inline` and works on caller-owned plain structs: no globals, no heap, no
// locks. Swift tests call these functions directly with fixed numbers. The thread handoff (who
// writes a snapshot, who reads it, and when) lives in the caller: spfk-au-host's
// HostTransportChannel.

/// How a snapshot's render anchor, or a rate change's start, is pinned to the render timeline.
typedef enum HostAnchorKindC {
    HostAnchorKindSample = 0,
    HostAnchorKindHostTime = 1,
    HostAnchorKindAdoption = 2,
} HostAnchorKindC;

typedef struct HostRateChangeC {
    HostAnchorKindC kind;
    int64_t sample;
    uint64_t hostTime;
    double rate;
} HostRateChangeC;

/// A snapshot has a fixed size, so it can be copied with plain assignment and owns nothing to free.
/// A play with more rate changes carries its newest ones, indexed from `firstChange`.
#define HostTransportMaxRateChanges 16

/// The transport as the host publishes it: a mapping while playing, a parked position while not.
///
/// Plain data with no pointers, so copying it is a memcpy and dropping it frees nothing. That is
/// what lets the render thread take one over without touching the allocator.
typedef struct HostTransportSnapshotC {
    /// The same for a republish of one play (its mapping plus added rate changes), so a listener
    /// keeps the folds it has made; changed by anything else (start, seek, stop).
    uint64_t identity;
    bool moving;
    bool cycling;

    /// `renderAnchor` is unbound; `anchorKind` says how to bind it.
    TimelineMappingC mapping;
    HostAnchorKindC anchorKind;
    int64_t anchorSample;
    uint64_t anchorHostTime;

    /// The mapping's changes from index `firstChange` on, in the order they take effect.
    int32_t firstChange;
    int32_t changeCount;
    HostRateChangeC changes[HostTransportMaxRateChanges];

    /// Reported seconds while stopped, at `mapping.rate`.
    double parkedPosition;

    /// Added to a mapping position to give the reported position.
    double positionOffset;

    double tempo;
    double timeSignatureNumerator;
    int64_t timeSignatureDenominator;

    /// Reported seconds.
    double cycleStart;
    double cycleEnd;

    double renderSampleRate;
} HostTransportSnapshotC;

/// One listener's view of the transport. Touched only by the render thread that renders that
/// listener, so it needs no synchronization of its own.
typedef struct HostTransportRenderStateC {
    HostTransportSnapshotC snapshot;
    bool hasSnapshot;

    /// The snapshot's mapping with its anchor bound, folded through every change before `nextChange`.
    TimelineMappingC active;
    int32_t nextChange;
    int64_t changeSamples[HostTransportMaxRateChanges];

    bool changedPending;
    bool changed;
    int64_t renderSample;
} HostTransportRenderStateC;

/// What the musical context and transport state blocks report.
typedef struct HostMusicalValuesC {
    double tempo;
    double timeSignatureNumerator;
    int64_t timeSignatureDenominator;
    double beatPosition;
    int64_t sampleOffsetToNextBeat;
    double measureDownbeatPosition;

    bool moving;
    bool cycling;
    bool changed;
    double samplePosition;
    double cycleStartBeat;
    double cycleEndBeat;
} HostMusicalValuesC;

// MARK: - Pure

/// The render sample `hostTime` falls on, from a timestamp that carries both clocks.
static inline int64_t hostTransportSampleAtHostTime(uint64_t hostTime, double timestampSample, uint64_t timestampHostTime,
                                                    double secondsPerHostTick, double renderSampleRate) {
    double ticks = hostTime >= timestampHostTime ? (double)(hostTime - timestampHostTime)
                                                 : -(double)(timestampHostTime - hostTime);
    return (int64_t)llround(timestampSample + ticks * secondsPerHostTick * renderSampleRate);
}

/// The values a listener reports at reported position `position`, moving at `rate` source seconds
/// per render second in `direction`.
static inline HostMusicalValuesC hostTransportValues(const HostTransportSnapshotC *snapshot, double position, double rate,
                                                     int32_t direction) {
    HostMusicalValuesC values = {0};
    double tempo = snapshot->tempo;
    double numerator = snapshot->timeSignatureNumerator;

    values.tempo = tempo * rate;
    values.timeSignatureNumerator = numerator;
    values.timeSignatureDenominator = snapshot->timeSignatureDenominator;
    values.moving = snapshot->moving;
    values.cycling = snapshot->cycling;
    values.samplePosition = position * snapshot->renderSampleRate;

    if (!(tempo > 0)) return values;

    double beat = position * tempo / 60.0;
    values.beatPosition = beat;
    values.measureDownbeatPosition = numerator > 0 ? floor(beat / numerator) * numerator : beat;
    values.cycleStartBeat = snapshot->cycleStart * tempo / 60.0;
    values.cycleEndBeat = snapshot->cycleEnd * tempo / 60.0;

    double beatsToNext = direction < 0 ? beat - floor(beat) : ceil(beat) - beat;
    if (beatsToNext > 0 && rate > 0) {
        values.sampleOffsetToNextBeat = (int64_t)llround(beatsToNext * 60.0 / tempo / rate * snapshot->renderSampleRate);
    }

    return values;
}

// MARK: - Render state

/// The bound sample of `change`, or `fallback` for one that cannot be bound.
static inline int64_t hostTransportBindChange(const HostRateChangeC *change, double timestampSample,
                                              uint64_t timestampHostTime, double secondsPerHostTick,
                                              double renderSampleRate, int64_t fallback) {
    switch (change->kind) {
        case HostAnchorKindSample: return change->sample;
        case HostAnchorKindHostTime:
            return hostTransportSampleAtHostTime(change->hostTime, timestampSample, timestampHostTime, secondsPerHostTick,
                                                 renderSampleRate);
        default: return fallback;
    }
}

/// Takes `snapshot` as the state's own at the cycle the timestamp describes. A snapshot of the same
/// identity keeps the folding already done; any other starts over from its anchor.
///
/// Host-time anchors are bound here, from the render timestamp, because only the render thread
/// knows which sample a host time falls on. A `secondsPerHostTick` of 0 binds them to the
/// timestamp's own sample, for timestamps without a valid host time.
static inline void hostTransportAdopt(HostTransportRenderStateC *state, const HostTransportSnapshotC *snapshot,
                                      double timestampSample, uint64_t timestampHostTime, double secondsPerHostTick) {
    double sampleRate = snapshot->renderSampleRate;
    bool continuing = state->hasSnapshot && state->snapshot.identity == snapshot->identity;

    if (!state->hasSnapshot || !continuing || state->snapshot.moving != snapshot->moving ||
        state->snapshot.cycling != snapshot->cycling) {
        state->changedPending = true;
    }

    if (!continuing) {
        int64_t anchor;
        switch (snapshot->anchorKind) {
            case HostAnchorKindSample: anchor = snapshot->anchorSample; break;
            case HostAnchorKindHostTime:
                anchor = hostTransportSampleAtHostTime(snapshot->anchorHostTime, timestampSample, timestampHostTime,
                                                       secondsPerHostTick, sampleRate);
                break;
            default: anchor = (int64_t)timestampSample; break;
        }

        state->active = snapshot->mapping;
        state->active.renderAnchor = anchor;
        state->nextChange = snapshot->firstChange;
    } else if (state->nextChange < snapshot->firstChange) {
        state->nextChange = snapshot->firstChange;
    }

    state->snapshot = *snapshot;
    state->hasSnapshot = true;

    for (int32_t i = 0; i < snapshot->changeCount; i++) {
        state->changeSamples[i] = hostTransportBindChange(&snapshot->changes[i], timestampSample, timestampHostTime,
                                                          secondsPerHostTick, sampleRate, INT64_MAX);
    }
}

/// Starts the cycle at `renderSample`: folds every rate change it has reached.
///
/// Called once per render, before the AU asks, so every block call within that render reports the
/// same position: the one at the render's first sample.
static inline void hostTransportBeginCycle(HostTransportRenderStateC *state, int64_t renderSample) {
    state->renderSample = renderSample;
    state->changed = state->changedPending;
    state->changedPending = false;

    if (!state->hasSnapshot) return;

    const HostTransportSnapshotC *snapshot = &state->snapshot;
    int32_t end = snapshot->firstChange + snapshot->changeCount;

    while (state->nextChange < end) {
        int32_t index = state->nextChange - snapshot->firstChange;
        int64_t sample = state->changeSamples[index];
        if (sample > renderSample) break;

        state->active = timelineFold(&state->active, sample, snapshot->changes[index].rate);
        state->nextChange++;
    }
}

/// What to report for the current cycle; all zero before any snapshot.
static inline HostMusicalValuesC hostTransportCurrentValues(const HostTransportRenderStateC *state) {
    if (!state->hasSnapshot) {
        HostMusicalValuesC none = {0};
        return none;
    }

    const HostTransportSnapshotC *snapshot = &state->snapshot;
    HostMusicalValuesC values;

    if (snapshot->moving) {
        double position = timelinePosition(&state->active, state->renderSample) + snapshot->positionOffset;
        values = hostTransportValues(snapshot, position, state->active.rate, state->active.direction);
    } else {
        double rate = snapshot->mapping.rate > 0 ? snapshot->mapping.rate : 1;
        values = hostTransportValues(snapshot, snapshot->parkedPosition, rate, 1);
    }

    values.changed = state->changed;
    return values;
}
