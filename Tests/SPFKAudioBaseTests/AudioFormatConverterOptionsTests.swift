// Copyright Ryan Francesconi. All Rights Reserved.

import Foundation
import Testing

@testable import SPFKAudioBase

struct AudioFormatConverterOptionsTests {
    // MARK: - Static Ranges

    @Test func supportedOutputFormatsContainsExpected() {
        let formats = AudioFormatConverterOptions.supportedOutputFormats
        #expect(formats.contains(.wav))
        #expect(formats.contains(.mp3))
        #expect(formats.contains(.flac))
        #expect(formats.contains(.m4a))
        #expect(formats.contains(.ogg))
    }

    // MARK: - Format Validation

    @Test func unsupportedFormatRejectsToNil() {
        var options = AudioFormatConverterOptions()
        options.format = .mp4 // Not in supportedOutputFormats
        #expect(options.format == nil)
    }

    @Test func supportedFormatAccepted() {
        var options = AudioFormatConverterOptions()
        options.format = .wav
        #expect(options.format == .wav)
    }

    // MARK: - Bit Depth Clamping

    @Test func bitsPerChannelClampedToLower() {
        var options = AudioFormatConverterOptions()
        options.bitsPerChannel = 8 // Below min of 16
        #expect(options.bitsPerChannel == 16)
    }

    @Test func bitsPerChannelClampedToUpper() {
        var options = AudioFormatConverterOptions()
        options.bitsPerChannel = 64 // Above max of 32
        #expect(options.bitsPerChannel == 32)
    }

    @Test func bitsPerChannelValidValue() {
        var options = AudioFormatConverterOptions()
        options.bitsPerChannel = 24
        #expect(options.bitsPerChannel == 24)
    }

    @Test func bitsPerChannelNil() {
        let options = AudioFormatConverterOptions()
        #expect(options.bitsPerChannel == nil)
    }

    // MARK: - Bit Rate Clamping

    @Test func bitRateClampedToLower() {
        var options = AudioFormatConverterOptions()
        options.bitRate = 1000 // Below min of 64000
        #expect(options.bitRate == 64000)
    }

    @Test func bitRateClampedToUpper() {
        var options = AudioFormatConverterOptions()
        options.bitRate = 1_000_000 // Above max of 320000
        #expect(options.bitRate == 320_000)
    }

    // MARK: - Codable

    @Test func codableRoundTrip() throws {
        var original = AudioFormatConverterOptions()
        original.format = .wav
        original.sampleRate = 48000
        original.bitsPerChannel = 24
        original.bitRate = 320_000
        original.channels = 2
        original.isInterleaved = true
        original.conflictScheme = .error
        original.bitDepthRule = .lessThanOrEqual

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AudioFormatConverterOptions.self, from: data)

        #expect(decoded == original)
    }

    @Test func codableNilOptionals() throws {
        let original = AudioFormatConverterOptions()

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(AudioFormatConverterOptions.self, from: data)

        #expect(decoded.format == nil)
        #expect(decoded.sampleRate == nil)
        #expect(decoded.bitsPerChannel == nil)
        #expect(decoded.channels == nil)
        #expect(decoded.isInterleaved == nil)
    }

    // MARK: - Validation at construction

    @Test func decodingAnUnsupportedFormatGivesNil() throws {
        let decoded = try JSONDecoder().decode(
            AudioFormatConverterOptions.self, from: Data(#"{"format":"mp4"}"#.utf8)
        )
        #expect(decoded.format == nil)
    }

    @Test(arguments: [(8, 1000, 16, 64000), (64, 1_000_000, 32, 320_000)] as [(UInt32, UInt32, UInt32, UInt32)])
    func decodingClampsDepthAndBitRate(depth: UInt32, rate: UInt32, clampedDepth: UInt32, clampedRate: UInt32) throws {
        let json = #"{"bitsPerChannel":\#(depth),"bitRate":\#(rate)}"#
        let decoded = try JSONDecoder().decode(AudioFormatConverterOptions.self, from: Data(json.utf8))
        #expect(decoded.bitsPerChannel == clampedDepth)
        #expect(decoded.bitRate == clampedRate)
    }

    @Test func initWithAnUnsupportedFormatGivesNil() {
        #expect(AudioFormatConverterOptions(format: .mp4).format == nil)
    }

    // MARK: - Format acceptance

    @Test func formatAcceptsSupportedTypes() {
        let supported: [AudioFileType] = [.wav, .aiff, .caf, .m4a, .mp3]
        for type in supported {
            var options = AudioFormatConverterOptions()
            options.format = type
            #expect(options.format == type)
        }
    }
}
