// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

import Accelerate
import Foundation

/// Computes spectrograms of mono samples to one ``SpectrogramConfiguration``.
///
/// A class for the FFT setup's lifetime. The setup, window and band weights are read-only after
/// `init`, so one analyzer may be used from several tasks at once.
public final class SpectrogramAnalyzer: Sendable {
    public let configuration: SpectrogramConfiguration
    public var bandCount: Int { configuration.bands.count }

    /// Read-only after `init`; vDSP allows concurrent transforms on one setup.
    private nonisolated(unsafe) let setup: vDSP_DFT_SetupD
    private let window: [Double]
    private let binCount: Int
    private let bandWeights: [Double]
    /// The bins each band has weight in, since a band covers a small part of the spectrum.
    private let bandBins: [Range<Int>]
    private let floor: Double
    private let referenceDecibels: Double

    public init(configuration: SpectrogramConfiguration) throws {
        let size = configuration.fftSize

        guard size >= 16, size & (size - 1) == 0 else {
            throw SpectrogramError.invalidConfiguration("FFT size \(size) is not a power of two of 16 or more")
        }
        guard configuration.hopSize > 0 else {
            throw SpectrogramError.invalidConfiguration("hop size \(configuration.hopSize)")
        }
        guard configuration.sampleRate > 0 else {
            throw SpectrogramError.invalidConfiguration("sample rate \(configuration.sampleRate)")
        }
        guard let setup = vDSP_DFT_zrop_CreateSetupD(nil, vDSP_Length(size), .FORWARD) else {
            throw SpectrogramError.invalidConfiguration("no FFT of size \(size)")
        }

        let binCount = size / 2 + 1
        self.binCount = binCount

        switch configuration.bands {
        case let .mel(count, minimumFrequency, maximumFrequency):
            guard count > 0, minimumFrequency >= 0, maximumFrequency > minimumFrequency,
                  maximumFrequency <= configuration.sampleRate / 2
            else {
                vDSP_DFT_DestroySetupD(setup)
                throw SpectrogramError.invalidConfiguration("\(count) mel bands from \(minimumFrequency) to \(maximumFrequency) Hz")
            }
            // The real transform returns twice the spectrum, so its squared magnitudes are four
            // times the power: the quarter is folded into the weights.
            bandWeights = MelFilterBank.weights(
                bandCount: count,
                binCount: binCount,
                sampleRate: configuration.sampleRate,
                minimumFrequency: minimumFrequency,
                maximumFrequency: maximumFrequency
            ).map { $0 / 4 }
        }

        let weights = bandWeights
        bandBins = (0 ..< configuration.bands.count).map { band in
            let row = weights[band * binCount ..< (band + 1) * binCount]
            guard let first = row.firstIndex(where: { $0 > 0 }), let last = row.lastIndex(where: { $0 > 0 }) else { return 0 ..< 0 }
            return first - row.startIndex ..< last - row.startIndex + 1
        }

        switch configuration.scaling {
        case let .decibels(reference, floor):
            guard reference > 0, floor > 0 else {
                vDSP_DFT_DestroySetupD(setup)
                throw SpectrogramError.invalidConfiguration("decibel reference \(reference), floor \(floor)")
            }
            self.floor = floor
            referenceDecibels = 10 * log10(max(floor, reference))
        }

        switch configuration.window {
        case .hann:
            window = (0 ..< size).map { 0.5 - 0.5 * cos(2 * .pi * Double($0) / Double(size)) }
        }

        self.setup = setup
        self.configuration = configuration
    }

    deinit {
        vDSP_DFT_DestroySetupD(setup)
    }

    /// The spectrogram of mono `samples` at the configuration's rate.
    public func spectrogram(of samples: [Float]) throws -> Spectrogram {
        let size = configuration.fftSize, hop = configuration.hopSize, half = size / 2
        let count = samples.count

        guard count > half else { throw SpectrogramError.tooFewSamples(count) }

        let padded = Self.reflected(samples, by: half)
        let frameCount = configuration.frameCount(forSampleCount: count)
        let bandCount = bandCount

        var values = [Float](repeating: 0, count: frameCount * bandCount)
        let scratch = FrameScratch(size: size, bandCount: bandCount)

        padded.withUnsafeBufferPointer { source in
            values.withUnsafeMutableBufferPointer { destination in
                guard let source = source.baseAddress, let destination = destination.baseAddress else { return }

                for frame in 0 ..< frameCount {
                    writeBands(ofFrameAt: source + frame * hop, to: destination + frame * bandCount, scratch: scratch)
                }
            }
        }

        return Spectrogram(frameCount: frameCount, bandCount: bandCount, values: values)
    }

    /// One frame: taper, real FFT, power, bands, decibels. Whole-vector calls throughout, so an
    /// unoptimized build costs little more than an optimized one.
    private func writeBands(
        ofFrameAt source: UnsafePointer<Double>,
        to destination: UnsafeMutablePointer<Float>,
        scratch: FrameScratch
    ) {
        let size = configuration.fftSize, half = size / 2
        let bandCount = bandCount

        vDSP_vmulD(source, 1, window, 1, scratch.frame, 1, vDSP_Length(size))

        // The real transform takes even samples as its real input and odd ones as its imaginary,
        // and returns the Nyquist bin's real part in the first imaginary slot.
        var input = DSPDoubleSplitComplex(realp: scratch.even, imagp: scratch.odd)
        scratch.frame.withMemoryRebound(to: DSPDoubleComplex.self, capacity: half) {
            vDSP_ctozD($0, 2, &input, 1, vDSP_Length(half))
        }
        vDSP_DFT_ExecuteD(setup, scratch.even, scratch.odd, scratch.real, scratch.imaginary)

        let nyquist = scratch.imaginary[0]
        scratch.imaginary[0] = 0
        var output = DSPDoubleSplitComplex(realp: scratch.real, imagp: scratch.imaginary)
        vDSP_zvmagsD(&output, 1, scratch.power, 1, vDSP_Length(half))
        scratch.power[half] = nyquist * nyquist

        bandWeights.withUnsafeBufferPointer { weights in
            guard let weights = weights.baseAddress else { return }

            for (band, bins) in bandBins.enumerated() {
                vDSP_dotprD(weights + band * binCount + bins.lowerBound, 1, scratch.power + bins.lowerBound, 1, scratch.bands + band, vDSP_Length(bins.count))
            }
        }

        var floor = floor, ten = 10.0, offset = -referenceDecibels
        var bandLength = Int32(bandCount)

        vDSP_vthrD(scratch.bands, 1, &floor, scratch.bands, 1, vDSP_Length(bandCount))
        vvlog10(scratch.decibels, scratch.bands, &bandLength)
        vDSP_vsmsaD(scratch.decibels, 1, &ten, &offset, scratch.decibels, 1, vDSP_Length(bandCount))
        vDSP_vdpsp(scratch.decibels, 1, destination, 1, vDSP_Length(bandCount))
    }

    /// `samples` as doubles with `length` samples mirrored about the first and the last one.
    private static func reflected(_ samples: [Float], by length: Int) -> [Double] {
        let count = samples.count
        var padded = [Double](repeating: 0, count: count + 2 * length)

        padded.withUnsafeMutableBufferPointer { destination in
            guard let destination = destination.baseAddress else { return }
            vDSP_vspdp(samples, 1, destination + length, 1, vDSP_Length(count))
        }
        for index in 0 ..< length {
            padded[index] = Double(samples[length - index])
            padded[length + count + index] = Double(samples[count - 2 - index])
        }
        return padded
    }
}

/// The buffers one frame's analysis reuses. A class for their lifetime.
private final class FrameScratch {
    let frame: UnsafeMutablePointer<Double>
    let even: UnsafeMutablePointer<Double>
    let odd: UnsafeMutablePointer<Double>
    let real: UnsafeMutablePointer<Double>
    let imaginary: UnsafeMutablePointer<Double>
    let power: UnsafeMutablePointer<Double>
    let bands: UnsafeMutablePointer<Double>
    let decibels: UnsafeMutablePointer<Double>

    init(size: Int, bandCount: Int) {
        func zeros(_ count: Int) -> UnsafeMutablePointer<Double> {
            let pointer = UnsafeMutablePointer<Double>.allocate(capacity: count)
            pointer.initialize(repeating: 0, count: count)
            return pointer
        }

        frame = zeros(size)
        even = zeros(size / 2)
        odd = zeros(size / 2)
        real = zeros(size / 2)
        imaginary = zeros(size / 2)
        power = zeros(size / 2 + 1)
        bands = zeros(bandCount)
        decibels = zeros(bandCount)
    }

    deinit {
        for pointer in [frame, even, odd, real, imaginary, power, bands, decibels] {
            pointer.deallocate()
        }
    }
}
