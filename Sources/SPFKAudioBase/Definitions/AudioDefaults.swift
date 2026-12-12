// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

import AVFoundation
import os
import SPFKBase

/// Process-wide audio format defaults, synchronized by a lock so any isolation domain can read them.
///
/// The lock is unchecked only because `AVAudioFormat` is `Sendable` from macOS 26; the format is
/// immutable, and every access goes through the lock.
public final class AudioDefaults: Sendable {
    static let defaultFormat: AVAudioFormat = .init(
        standardFormatWithSampleRate: 48000,
        channels: 2,
    ) ?? AVAudioFormat()

    public static let shared = AudioDefaults()

    private struct State {
        var systemFormat: AVAudioFormat = AudioDefaults.defaultFormat
        var minimumSampleRateSupported: Double = 44100
        var enforceMinimumSampleRate = false

        func isSupported(sampleRate: Double) -> Bool {
            guard enforceMinimumSampleRate else {
                return sampleRate > 0
            }

            return sampleRate >= minimumSampleRateSupported
        }
    }

    private let state = OSAllocatedUnfairLock(uncheckedState: State())

    private init() {}

    public var minimumSampleRateSupported: Double {
        state.withLock { $0.minimumSampleRateSupported }
    }

    public var enforceMinimumSampleRate: Bool {
        state.withLock { $0.enforceMinimumSampleRate }
    }

    public var systemFormat: AVAudioFormat {
        state.withLockUnchecked { $0.systemFormat }
    }

    public var sampleRate: Double {
        systemFormat.sampleRate
    }

    /// Update to sync to the current device
    public func update(systemFormat newValue: AVAudioFormat) {
        let accepted = state.withLock { state in
            let supported = !state.enforceMinimumSampleRate || newValue.sampleRate >= state.minimumSampleRateSupported
            if supported { state.systemFormat = newValue }
            return supported
        }

        if !accepted {
            Log.debug(newValue.sampleRate, "isn't a supported sample rate, so ignoring this setting")
        }
    }

    public func isSupported(sampleRate: Double) -> Bool {
        state.withLock { $0.isSupported(sampleRate: sampleRate) }
    }

    public func update(minimumSampleRateSupported: Double) {
        guard minimumSampleRateSupported > 0 else { return }

        state.withLock { $0.minimumSampleRateSupported = minimumSampleRateSupported }
    }

    public func update(enforceMinimumSampleRate: Bool) {
        state.withLock { $0.enforceMinimumSampleRate = enforceMinimumSampleRate }
    }
}
