// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

import Foundation

/// Frames of frequency bands, time first.
public struct Spectrogram: Sendable, Equatable {
    public let frameCount: Int
    public let bandCount: Int

    /// `frameCount * bandCount` values, each frame's bands together, lowest band first.
    public let values: [Float]

    public init(frameCount: Int, bandCount: Int, values: [Float]) {
        precondition(values.count == frameCount * bandCount)
        self.frameCount = frameCount
        self.bandCount = bandCount
        self.values = values
    }

    public subscript(frame frame: Int, band band: Int) -> Float {
        values[frame * bandCount + band]
    }
}

public enum SpectrogramError: Error, LocalizedError, Equatable {
    /// The configuration cannot be analyzed with; the string names the value.
    case invalidConfiguration(String)
    /// Fewer samples than the reflection at each end needs, more than half an FFT.
    case tooFewSamples(Int)
    /// The source's rate is not the configuration's.
    case sampleRateMismatch(source: Double, expected: Double)

    public var errorDescription: String? {
        switch self {
        case let .invalidConfiguration(reason): "The spectrogram configuration is not usable: \(reason)"
        case let .tooFewSamples(count): "\(count) samples are too few for a spectrogram"
        case let .sampleRateMismatch(source, expected): "The audio is at \(source) Hz and the spectrogram expects \(expected) Hz"
        }
    }
}
