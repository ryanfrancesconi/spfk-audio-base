// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

import Accelerate
import AVFAudio
import Foundation
import SPFKBase

public enum MonoPCMReaderError: Error, LocalizedError, Equatable {
    /// The source's format has no float channel data to read.
    case unreadableFormat
    /// A stretch before the read position was asked of a source that cannot seek.
    case cannotRewind(to: AVAudioFramePosition, from: AVAudioFramePosition)

    public var errorDescription: String? {
        switch self {
        case .unreadableFormat: "The audio's format could not be read"
        case let .cannotRewind(to, from): "The audio cannot be read back at frame \(to) from frame \(from)"
        }
    }
}

/// Reads stretches of a PCM source as mono, each frame the mean of its channels.
///
/// A ``SeekablePCMSource`` is moved to each stretch. Any other source is read forward and the
/// frames between stretches discarded, so its stretches must ascend, and it must be unread when
/// handed over.
public struct MonoPCMReader {
    public let source: any SequentialPCMSource

    private let buffer: AVAudioPCMBuffer
    private var position: AVAudioFramePosition = 0

    private static let chunkFrames: AVAudioFrameCount = 32768

    public init(source: any SequentialPCMSource) throws {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: Self.chunkFrames),
              buffer.floatChannelData != nil
        else { throw MonoPCMReaderError.unreadableFormat }

        self.source = source
        self.buffer = buffer
    }

    /// The frames of `range` as mono, fewer when the source ends inside it. A source's stated
    /// length is not trusted: the read stops where the source does.
    public mutating func samples(inFrames range: Range<AVAudioFramePosition>) async throws -> [Float] {
        try await move(to: range.lowerBound)

        var samples: [Float] = []
        samples.reserveCapacity(Int(min(AVAudioFramePosition(range.count), max(source.totalFrameCount, 0))))

        var remaining = AVAudioFramePosition(range.count)
        while remaining > 0 {
            try Task.checkCancellation()
            let read = try await readChunk(upTo: remaining)
            guard read > 0 else { break }

            appendMono(frameCount: Int(read), to: &samples)
            remaining -= AVAudioFramePosition(read)
        }
        return samples
    }

    private mutating func move(to frame: AVAudioFramePosition) async throws {
        if let seekable = source as? any SeekablePCMSource {
            if seekable.framePosition != frame {
                try await seekable.seek(toFrame: frame)
            }
            position = frame
            return
        }

        guard frame >= position else { throw MonoPCMReaderError.cannotRewind(to: frame, from: position) }

        while position < frame {
            try Task.checkCancellation()
            guard try await readChunk(upTo: frame - position) > 0 else { return }
        }
    }

    private mutating func readChunk(upTo limit: AVAudioFramePosition) async throws -> AVAudioFrameCount {
        let wanted = AVAudioFrameCount(min(limit, AVAudioFramePosition(Self.chunkFrames)))
        let read = try await source.readNextChunk(into: buffer, frameCount: wanted)
        position += AVAudioFramePosition(read)
        return read
    }

    /// Channels are summed in order and divided by their count.
    private func appendMono(frameCount: Int, to samples: inout [Float]) {
        guard let channels = buffer.floatChannelData else { return }

        let channelCount = Int(buffer.format.channelCount)
        let start = samples.count
        samples.append(contentsOf: UnsafeBufferPointer(start: channels[0], count: frameCount))
        guard channelCount > 1 else { return }

        samples.withUnsafeMutableBufferPointer { destination in
            guard let mono = destination.baseAddress.map({ $0 + start }) else { return }

            for channel in 1 ..< channelCount {
                vDSP_vadd(mono, 1, channels[channel], 1, mono, 1, vDSP_Length(frameCount))
            }
            if channelCount == 2 {
                var half: Float = 0.5
                vDSP_vsmul(mono, 1, &half, mono, 1, vDSP_Length(frameCount))
                return
            }

            // A true division per frame: vDSP's divides by a reciprocal, which rounds differently.
            let divisor = Float(channelCount)
            for frame in 0 ..< frameCount {
                mono[frame] /= divisor
            }
        }
    }
}
