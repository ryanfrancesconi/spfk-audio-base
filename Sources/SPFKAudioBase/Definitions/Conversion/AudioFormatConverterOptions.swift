// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

import Foundation
import SPFKBase
import SPFKFileSystem

/// Options controlling an audio format conversion.
///
/// Leave any property `nil` to adopt the corresponding value from the input file.
/// `bitRate` assumes a stereo bit rate; the converter halves it for mono output.
public struct AudioFormatConverterOptions: Hashable, Sendable {
    // MARK: - Static

    /// Formats supported for output conversion.
    public static let supportedOutputFormats: [AudioFileType] = [
        .wav, .aiff, .caf,
        .m4a, .mp3,
        .flac, .ogg, .opus,
    ]

    public static let supportedOutputFormatsString: String = {
        var parts = AudioFormatConverterOptions.supportedOutputFormats
            .map { $0.pathExtension.uppercased() }

        if parts.count > 1 { parts[parts.count - 1] = "and \(parts[parts.count - 1])" }
        return parts.joined(separator: ", ")
    }()

    /// Discrete bit depths supported for PCM output.
    public static let supportedBitsPerChannel: [UInt32] = [16, 24, 32]

    /// Discrete encoder bit rates in bits per second supported for compressed output.
    public static let supportedBitRates: [UInt32] = [64000, 96000, 128_000, 160_000, 192_000, 256_000, 320_000]

    /// Discrete sample rates in Hertz supported for conversion.
    public static let supportedSampleRates: [Double] = [22050, 44100, 48000, 88200, 96000]

    /// Supported output channel counts.
    public static let supportedChannelCounts: [UInt32] = [1, 2]

    /// Clamping range derived from ``supportedBitsPerChannel``.
    public static var bitsPerChannelRange: ClosedRange<UInt32> {
        supportedBitsPerChannel.first! ... supportedBitsPerChannel.last!
    }

    /// Clamping range derived from ``supportedBitRates``.
    public static var bitRateRange: ClosedRange<UInt32> {
        supportedBitRates.first! ... supportedBitRates.last!
    }

    // MARK: - Properties

    /// The target audio file format. Only values in ``supportedOutputFormats`` are accepted.
    public var format: AudioFileType? {
        didSet { format = Self.supported(format) }
    }

    /// Sample Rate in Hertz
    public var sampleRate: Double?

    /// Bits per channel for PCM output (clamped to ``bitsPerChannelRange``).
    public var bitsPerChannel: UInt32? {
        didSet { bitsPerChannel = Self.clampedBitsPerChannel(bitsPerChannel) }
    }

    /// Encoder bit rate in bits per second for compressed output (clamped to ``bitRateRange``).
    public var bitRate: UInt32 = 256_000 {
        didSet { bitRate = Self.clampedBitRate(bitRate) }
    }

    /// Controls whether bit depth upsampling is allowed. Defaults to ``BitDepthRule/any``.
    public var bitDepthRule: BitDepthRule = .any

    /// Target channel count, or `nil` to preserve the source channel layout.
    public var channels: UInt32?

    /// Maps to PCM Conversion format option `AVLinearPCMIsNonInterleaved`
    public var isInterleaved: Bool?

    /// Whether to overwrite an existing output file, rename it, or throw an error if it exists
    public var conflictScheme: FileConflictScheme = .overwrite

    // MARK: - Initializers

    /// Creates default options (all values `nil`, adopting the input file's properties).
    public init() {}

    /// Creates options targeting the given format with all other values at their defaults.
    public init(format: AudioFileType, conflictScheme: FileConflictScheme = .overwrite) {
        self.format = Self.supported(format)
        self.conflictScheme = conflictScheme
    }

    // MARK: - Validation

    private static func supported(_ format: AudioFileType?) -> AudioFileType? {
        guard let format, supportedOutputFormats.contains(format) else { return nil }
        return format
    }

    private static func clampedBitsPerChannel(_ value: UInt32?) -> UInt32? {
        guard let value else { return nil }

        if value < bitsPerChannelRange.lowerBound {
            Log.error("bitsPerChannel is too low and will be clamped", value)
        }

        return value.clamped(to: bitsPerChannelRange)
    }

    private static func clampedBitRate(_ value: UInt32) -> UInt32 {
        if value < bitRateRange.lowerBound {
            Log.error("bitRate is too low \(value) and will be clamped to \(bitRateRange). Did you *= 1000?")
        }

        return value.clamped(to: bitRateRange)
    }
}

// MARK: - Codable

extension AudioFormatConverterOptions: Codable {
    /// Every key is optional, since older presets lack some of them.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AudioFormatConverterOptions()

        format = Self.supported(try container.decodeIfPresent(AudioFileType.self, forKey: .format))
        sampleRate = try container.decodeIfPresent(Double.self, forKey: .sampleRate) ?? defaults.sampleRate
        bitsPerChannel = Self.clampedBitsPerChannel(try container.decodeIfPresent(UInt32.self, forKey: .bitsPerChannel))
        bitRate = Self.clampedBitRate(try container.decodeIfPresent(UInt32.self, forKey: .bitRate) ?? defaults.bitRate)
        bitDepthRule = try container.decodeIfPresent(BitDepthRule.self, forKey: .bitDepthRule) ?? defaults.bitDepthRule
        channels = try container.decodeIfPresent(UInt32.self, forKey: .channels) ?? defaults.channels
        isInterleaved = try container.decodeIfPresent(Bool.self, forKey: .isInterleaved) ?? defaults.isInterleaved
        conflictScheme = try container.decodeIfPresent(FileConflictScheme.self, forKey: .conflictScheme) ?? defaults.conflictScheme
    }
}
