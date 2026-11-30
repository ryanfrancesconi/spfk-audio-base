// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

import AVFAudio
import Foundation
import SPFKBase
import SPFKTesting
import Testing

@testable import SPFKAudioBase

@Suite(.tags(.file))
struct SpectrogramAnalyzerTests {
    /// CLAP's recipe, the one the reference was computed with.
    private static func logMel(sampleRate: Double) -> SpectrogramConfiguration {
        SpectrogramConfiguration(
            sampleRate: sampleRate,
            fftSize: 1024,
            hopSize: 480,
            bands: .mel(count: 64, minimumFrequency: 50, maximumFrequency: 14000),
            scaling: .decibels(reference: 1, floor: 1e-10)
        )
    }

    /// `tabla.wav`'s first two seconds as mono, by `ClapFeatureExtractor` (transformers 5.24.1).
    private static func reference() throws -> [Float] {
        let url = try #require(Bundle.module.url(forResource: "tabla-logmel-2s", withExtension: "f32"))
        return try Data(contentsOf: url).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    private static func sine(frequency: Double, sampleRate: Double, count: Int) -> [Float] {
        (0 ..< count).map { Float(0.5 * sin(2 * .pi * frequency * Double($0) / sampleRate)) }
    }

    /// Measured 7.6e-6 dB at worst; the tolerance is a thousandth of a decibel.
    @Test func matchesTheReferenceSpectrogram() throws {
        let source = try ArrayPCMSource(url: TestBundleResources.shared.tabla_wav)
        let rate = source.processingFormat.sampleRate
        let samples = Array(source.mono.prefix(Int(2 * rate)))
        let reference = try Self.reference()

        let spectrogram = try SpectrogramAnalyzer(configuration: Self.logMel(sampleRate: rate)).spectrogram(of: samples)

        #expect(spectrogram.bandCount == 64)
        #expect(spectrogram.frameCount == 1 + samples.count / 480)
        try #require(spectrogram.values.count == reference.count)

        let worst = zip(spectrogram.values, reference).map { abs($0 - $1) }.max() ?? .infinity
        #expect(worst < 0.001, "largest difference \(worst) dB")
    }

    @Test func sourceOverATimeRangeEqualsItsSamples() async throws {
        let whole = try ArrayPCMSource(url: TestBundleResources.shared.tabla_wav)
        let rate = whole.processingFormat.sampleRate
        let analyzer = try SpectrogramAnalyzer(configuration: Self.logMel(sampleRate: rate))

        let forward = try await analyzer.spectrogram(of: whole, range: 0 ... 2)
        #expect(forward == (try analyzer.spectrogram(of: Array(whole.mono.prefix(Int(2 * rate))))))

        let seekable = try SeekableArrayPCMSource(channels: whole.channels, sampleRate: rate)
        let middle = try await analyzer.spectrogram(of: seekable, range: 1 ... 3)
        let expected = try analyzer.spectrogram(of: Array(whole.mono[Int(rate) ..< Int(3 * rate)]))
        #expect(middle == expected)
        #expect(seekable.seeks == [AVAudioFramePosition(rate)])
    }

    @Test func wholeSourceEqualsItsSamples() async throws {
        let source = try ArrayPCMSource(url: TestBundleResources.shared.tabla_wav)
        let analyzer = try SpectrogramAnalyzer(configuration: Self.logMel(sampleRate: source.processingFormat.sampleRate))

        let fromSource = try await analyzer.spectrogram(of: source)

        #expect(fromSource == (try analyzer.spectrogram(of: source.mono)))
        #expect(fromSource.frameCount == 1 + source.mono.count / 480)
    }

    @Test func sourceAtAnotherRateThrows() async throws {
        let source = try ArrayPCMSource(channels: [Self.sine(frequency: 440, sampleRate: 44100, count: 44100)], sampleRate: 44100)
        let analyzer = try SpectrogramAnalyzer(configuration: Self.logMel(sampleRate: 48000))

        await #expect(throws: SpectrogramError.sampleRateMismatch(source: 44100, expected: 48000)) {
            _ = try await analyzer.spectrogram(of: source)
        }
    }

    @Test func toneLandsInTheBandThatHoldsItsFrequency() throws {
        let rate = 48000.0
        let analyzer = try SpectrogramAnalyzer(configuration: Self.logMel(sampleRate: rate))

        func loudestBand(_ frequency: Double) throws -> Int {
            let spectrogram = try analyzer.spectrogram(of: Self.sine(frequency: frequency, sampleRate: rate, count: 48000))
            let middle = (0 ..< 64).map { spectrogram[frame: spectrogram.frameCount / 2, band: $0] }
            return try #require(middle.indices.max { middle[$0] < middle[$1] })
        }

        let low = try loudestBand(300), middle = try loudestBand(3000), high = try loudestBand(12000)
        #expect(low < middle)
        #expect(middle < high)

        // A band's triangle runs from its lower edge to the edge two above it.
        let edges = (0 ..< 66).map {
            MelFilterBank.hertz(fromMel: MelFilterBank.mel(fromHertz: 50)
                + (MelFilterBank.mel(fromHertz: 14000) - MelFilterBank.mel(fromHertz: 50)) * Double($0) / 65)
        }
        #expect(edges[middle] < 3000)
        #expect(edges[middle + 2] > 3000)
    }

    @Test func silenceSitsOnTheFloor() throws {
        let analyzer = try SpectrogramAnalyzer(configuration: Self.logMel(sampleRate: 48000))

        let spectrogram = try analyzer.spectrogram(of: [Float](repeating: 0, count: 4800))

        #expect(spectrogram.frameCount == 11)
        #expect(spectrogram.values.allSatisfy { $0 == -100 })
    }

    @Test func unusableConfigurationsAndInputsThrow() throws {
        var notAPowerOfTwo = Self.logMel(sampleRate: 48000)
        notAPowerOfTwo.fftSize = 1000
        var aboveNyquist = Self.logMel(sampleRate: 22050)
        aboveNyquist.bands = .mel(count: 64, minimumFrequency: 50, maximumFrequency: 14000)
        var noHop = Self.logMel(sampleRate: 48000)
        noHop.hopSize = 0

        for configuration in [notAPowerOfTwo, aboveNyquist, noHop] {
            #expect(throws: SpectrogramError.self) { _ = try SpectrogramAnalyzer(configuration: configuration) }
        }

        let analyzer = try SpectrogramAnalyzer(configuration: Self.logMel(sampleRate: 48000))
        #expect(throws: SpectrogramError.tooFewSamples(512)) {
            _ = try analyzer.spectrogram(of: [Float](repeating: 0, count: 512))
        }
        #expect(throws: SpectrogramError.tooFewSamples(0)) { _ = try analyzer.spectrogram(of: []) }
    }

    @Test func oneAnalyzerServesConcurrentCallers() async throws {
        let analyzer = try SpectrogramAnalyzer(configuration: Self.logMel(sampleRate: 48000))
        let inputs = [220.0, 880, 3520, 7040].map { Self.sine(frequency: $0, sampleRate: 48000, count: 24000) }
        let serial = try inputs.map { try analyzer.spectrogram(of: $0) }

        let concurrent = try await withThrowingTaskGroup(of: (Int, Spectrogram).self) { group in
            for (index, input) in inputs.enumerated() {
                group.addTask { try (index, analyzer.spectrogram(of: input)) }
            }
            return try await group.reduce(into: [Int: Spectrogram]()) { $0[$1.0] = $1.1 }
        }

        for (index, spectrogram) in concurrent {
            #expect(spectrogram == serial[index])
        }
    }
}
