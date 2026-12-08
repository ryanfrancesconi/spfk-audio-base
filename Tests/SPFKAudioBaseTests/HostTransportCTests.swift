// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

import Foundation
import SPFKAudioBaseC
import Testing

/// The render-side arithmetic behind a hosted AU's musical context and transport state.
struct HostTransportCTests {
    private let sampleRate: Double = 48000

    private func snapshot(
        identity: UInt64 = 1,
        moving: Bool = true,
        anchor: Int64 = 1000,
        sourceAnchor: Double = 1,
        rate: Double = 1,
        direction: Int32 = 1,
        loop: Range<Double>? = nil,
        changes: [HostRateChangeC] = [],
        firstChange: Int32 = 0
    ) -> HostTransportSnapshotC {
        var snapshot = HostTransportSnapshotC()
        snapshot.identity = identity
        snapshot.moving = moving
        snapshot.mapping = TimelineMappingC(
            renderAnchor: 0,
            sourceAnchor: sourceAnchor,
            rate: rate,
            direction: direction,
            loopStart: loop?.lowerBound ?? 0,
            loopEnd: loop?.upperBound ?? 0,
            renderSampleRate: sampleRate
        )
        snapshot.anchorKind = HostAnchorKindSample
        snapshot.anchorSample = anchor
        snapshot.firstChange = firstChange
        snapshot.changeCount = Int32(changes.count)
        withUnsafeMutablePointer(to: &snapshot.changes) {
            $0.withMemoryRebound(to: HostRateChangeC.self, capacity: Int(HostTransportMaxRateChanges)) { slots in
                for (index, change) in changes.enumerated() { slots[index] = change }
            }
        }
        snapshot.tempo = 120
        snapshot.timeSignatureNumerator = 4
        snapshot.timeSignatureDenominator = 4
        snapshot.renderSampleRate = sampleRate
        return snapshot
    }

    private func change(at sample: Int64, rate: Double) -> HostRateChangeC {
        HostRateChangeC(kind: HostAnchorKindSample, sample: sample, hostTime: 0, rate: rate)
    }

    private func values(_ state: inout HostTransportRenderStateC, at sample: Int64) -> HostMusicalValuesC {
        hostTransportBeginCycle(&state, sample)
        return hostTransportCurrentValues(&state)
    }

    private func adopted(_ snapshot: HostTransportSnapshotC, timestampSample: Double = 0) -> HostTransportRenderStateC {
        var state = HostTransportRenderStateC()
        var snapshot = snapshot
        hostTransportAdopt(&state, &snapshot, timestampSample, 0, 0)
        return state
    }

    // MARK: - Values

    /// Tempo is scaled by the rate; beats stay in source beats, and the offset to the next beat is in
    /// render samples at the rate.
    @Test func valuesAtAPositionUnderARate() {
        var snapshot = snapshot()
        let values = hostTransportValues(&snapshot, 3.25, 0.5, 1)

        #expect(values.tempo == 60)
        #expect(values.beatPosition == 6.5)
        #expect(values.measureDownbeatPosition == 4)
        #expect(values.sampleOffsetToNextBeat == 24000)
        #expect(values.samplePosition == 3.25 * sampleRate)
    }

    @Test func aWholeBeatHasNoOffset() {
        var snapshot = snapshot()
        #expect(hostTransportValues(&snapshot, 2, 1, 1).sampleOffsetToNextBeat == 0)
    }

    /// Played in reverse, the next beat is the one below.
    @Test func reverseCountsToTheBeatBelow() {
        var snapshot = snapshot()
        let values = hostTransportValues(&snapshot, 3.25, 1, -1)
        // Beat 6.5: half a beat down to 6, a quarter second at 120 bpm.
        #expect(values.sampleOffsetToNextBeat == 12000)
    }

    @Test func cycleBoundsAreInBeats() {
        var snapshot = snapshot()
        snapshot.cycling = true
        snapshot.cycleStart = 1
        snapshot.cycleEnd = 3
        let values = hostTransportValues(&snapshot, 1, 1, 1)
        #expect(values.cycling)
        #expect(values.cycleStartBeat == 2)
        #expect(values.cycleEndBeat == 6)
    }

    // MARK: - Render state

    @Test func beforeAnyAdoptionNothingIsReported() {
        var state = HostTransportRenderStateC()
        let values = values(&state, at: 5000)
        #expect(values.tempo == 0)
        #expect(!values.moving)
    }

    @Test func beforeTheAnchorThePositionHolds() {
        var state = adopted(snapshot(anchor: 1000, sourceAnchor: 1))
        #expect(values(&state, at: 500).beatPosition == 2)
    }

    @Test func thePositionAdvancesFromTheAnchorAndAddsTheOffset() {
        var snapshot = snapshot(anchor: 1000, sourceAnchor: 1)
        snapshot.positionOffset = 0.5
        var state = adopted(snapshot)
        let values = values(&state, at: 1000 + 24000)
        #expect(values.samplePosition == 2 * sampleRate)
        #expect(values.beatPosition == 4)
    }

    @Test func aLoopWraps() {
        var state = adopted(snapshot(anchor: 1000, sourceAnchor: 1, loop: 1 ..< 2))
        let values = values(&state, at: 1000 + 72000)
        #expect(values.beatPosition == 3, "1.5 s into a one-second loop from 1 s wraps to 1.5 s")
    }

    @Test func aRateChangeFoldsAtItsSample() {
        let snapshot = snapshot(anchor: 0, sourceAnchor: 1, changes: [change(at: 48000, rate: 2)])
        var state = adopted(snapshot)

        #expect(values(&state, at: 48000).samplePosition == 2 * sampleRate)
        let later = values(&state, at: 96000)
        #expect(later.samplePosition == 4 * sampleRate, "one second at 1x, then one at 2x")
        #expect(later.tempo == 240)
    }

    /// A republish of the same play keeps the folds already made; a new play starts over.
    @Test func identityDecidesWhetherFoldsAreKept() {
        var state = adopted(snapshot(anchor: 0, sourceAnchor: 1, changes: [change(at: 48000, rate: 2)]))
        _ = values(&state, at: 96000)

        var more = snapshot(anchor: 0, sourceAnchor: 1, changes: [change(at: 48000, rate: 2), change(at: 144_000, rate: 1)])
        hostTransportAdopt(&state, &more, 96000, 0, 0)
        #expect(values(&state, at: 192_000).samplePosition == 7 * sampleRate, "from 1 s: 1 s at 1x, 2 s at 2x, 1 s at 1x")

        var restarted = snapshot(identity: 2, anchor: 192_000, sourceAnchor: 0)
        hostTransportAdopt(&state, &restarted, 192_000, 0, 0)
        #expect(values(&state, at: 240_000).samplePosition == 1 * sampleRate)
    }

    /// A snapshot carrying only its newest changes resumes from the first one it carries.
    @Test func changesAreIndexedAcrossSnapshots() {
        var state = adopted(snapshot(anchor: 0, sourceAnchor: 0, changes: [change(at: 48000, rate: 2)]))
        _ = values(&state, at: 48000)

        var trimmed = snapshot(anchor: 0, sourceAnchor: 0, changes: [change(at: 96000, rate: 1)], firstChange: 1)
        hostTransportAdopt(&state, &trimmed, 48000, 0, 0)
        #expect(values(&state, at: 144_000).samplePosition == 4 * sampleRate, "1 s at 1x, 1 s at 2x, 1 s at 1x")
    }

    @Test func aHostTimeAnchorIsBoundFromTheTimestamp() {
        var snapshot = snapshot(sourceAnchor: 0)
        snapshot.anchorKind = HostAnchorKindHostTime
        snapshot.anchorHostTime = 1_500_000

        var state = HostTransportRenderStateC()
        // One tick a microsecond: the anchor is half a second after the timestamp's sample 10 000.
        hostTransportAdopt(&state, &snapshot, 10000, 1_000_000, 1e-6)
        #expect(state.active.renderAnchor == 10000 + 24000)
    }

    @Test func anAdoptionAnchorIsTheAdoptingCycle() {
        var snapshot = snapshot(sourceAnchor: 0)
        snapshot.anchorKind = HostAnchorKindAdoption
        let state = adopted(snapshot, timestampSample: 7000)
        #expect(state.active.renderAnchor == 7000)
    }

    @Test func aStoppedTransportReportsItsParkedPosition() {
        var parked = snapshot(moving: false)
        parked.parkedPosition = 2
        var state = adopted(parked)
        let values = values(&state, at: 99999)

        #expect(!values.moving)
        #expect(values.beatPosition == 4)
        #expect(values.samplePosition == 2 * sampleRate)
        #expect(values.tempo == 120)
    }

    @Test func aParkedTransportReportsTheTempoAtItsRate() {
        var parked = snapshot(moving: false, rate: 0.5)
        parked.parkedPosition = 2
        var state = adopted(parked)
        let values = values(&state, at: 0)

        #expect(values.tempo == 60)
        #expect(values.beatPosition == 4, "beats stay in source beats")
    }

    /// `changed` is reported on the first cycle after a new play or a start or stop, and only then.
    @Test func changedIsReportedOnce() {
        var state = adopted(snapshot())
        #expect(values(&state, at: 2000).changed)
        #expect(!values(&state, at: 2512).changed)

        var same = snapshot()
        hostTransportAdopt(&state, &same, 3024, 0, 0)
        #expect(!values(&state, at: 3024).changed, "a republish of the same play is not a change")

        var stopped = snapshot(moving: false)
        hostTransportAdopt(&state, &stopped, 3536, 0, 0)
        #expect(values(&state, at: 3536).changed)
    }
}
