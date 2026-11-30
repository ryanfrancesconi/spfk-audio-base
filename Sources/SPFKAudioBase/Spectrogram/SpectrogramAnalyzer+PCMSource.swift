// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

import AVFAudio
import Foundation
import SPFKBase

public extension SpectrogramAnalyzer {
    /// The spectrogram of `source` as mono, over `range` in seconds or over all of it.
    ///
    /// The stretch is held in memory as samples while it is analyzed. The source must be at the
    /// configuration's rate, and unread unless it can seek.
    func spectrogram(
        of source: any SequentialPCMSource,
        range: ClosedRange<TimeInterval>? = nil
    ) async throws -> Spectrogram {
        let rate = source.processingFormat.sampleRate

        guard rate == configuration.sampleRate else {
            throw SpectrogramError.sampleRateMismatch(source: rate, expected: configuration.sampleRate)
        }

        let frames: Range<AVAudioFramePosition> = if let range {
            AVAudioFramePosition(max(0, range.lowerBound) * rate) ..< AVAudioFramePosition(max(0, range.upperBound) * rate)
        } else {
            0 ..< .max
        }

        var reader = try MonoPCMReader(source: source)
        return try await spectrogram(of: reader.samples(inFrames: frames))
    }
}
