// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

import Foundation

/// How a ``SpectrogramAnalyzer`` turns mono samples into frames of frequency bands.
///
/// Frames are centered on multiples of ``hopSize``, the signal reflected about each end for half
/// an FFT, so `n` samples give `1 + n / hopSize` frames.
public struct SpectrogramConfiguration: Sendable, Hashable {
    /// The rate of the samples analyzed, in Hz. The analyzer does not resample.
    public var sampleRate: Double

    /// Samples per frame, a power of two.
    public var fftSize: Int

    /// Samples between the starts of consecutive frames.
    public var hopSize: Int

    public var window: SpectrogramWindow
    public var bands: SpectrogramBandLayout
    public var scaling: SpectrogramScaling

    public init(
        sampleRate: Double,
        fftSize: Int,
        hopSize: Int,
        window: SpectrogramWindow = .hann,
        bands: SpectrogramBandLayout,
        scaling: SpectrogramScaling
    ) {
        self.sampleRate = sampleRate
        self.fftSize = fftSize
        self.hopSize = hopSize
        self.window = window
        self.bands = bands
        self.scaling = scaling
    }

    /// The frames `sampleCount` samples give.
    public func frameCount(forSampleCount sampleCount: Int) -> Int {
        1 + sampleCount / hopSize
    }
}

/// The taper applied to each frame.
public enum SpectrogramWindow: Sendable, Hashable {
    /// Periodic Hann: `0.5 - 0.5 cos(2 pi n / N)`.
    case hann
}

/// The frequency bands the power spectrum is gathered into.
public enum SpectrogramBandLayout: Sendable, Hashable {
    /// `count` triangular bands evenly spaced on Slaney's mel scale (linear below 1 kHz,
    /// logarithmic above) from `minimumFrequency` to `maximumFrequency` in Hz, each scaled by
    /// 2 over its width so bands hold about equal energy for a flat spectrum.
    case mel(count: Int, minimumFrequency: Double, maximumFrequency: Double)

    public var count: Int {
        switch self {
        case let .mel(count, _, _): count
        }
    }
}

/// How a band's power becomes the value stored.
public enum SpectrogramScaling: Sendable, Hashable {
    /// `10 log10(max(power, floor) / reference)`.
    case decibels(reference: Double, floor: Double)
}
