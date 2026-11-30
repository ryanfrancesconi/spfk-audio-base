// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

import AVFAudio
import Foundation
import SPFKAudioBase
import SPFKBase

/// Channels of samples served front to back, at most `chunkLimit` frames a read.
class ArrayPCMSource: SequentialPCMSource {
    let channels: [[Float]]
    let processingFormat: AVAudioFormat
    let chunkLimit: Int
    var cursor = 0
    var readCount = 0

    var totalFrameCount: AVAudioFramePosition { AVAudioFramePosition(channels[0].count) }

    init(channels: [[Float]], sampleRate: Double, chunkLimit: Int = 1000) throws {
        let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | AudioChannelLayoutTag(channels.count))
        guard let layout else { throw MonoPCMReaderError.unreadableFormat }

        self.channels = channels
        self.chunkLimit = chunkLimit
        processingFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, interleaved: false, channelLayout: layout)
    }

    /// Every channel of `url`.
    convenience init(url: URL, chunkLimit: Int = 1000) throws {
        let file = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              let data = buffer.floatChannelData
        else { throw MonoPCMReaderError.unreadableFormat }
        try file.read(into: buffer)

        let count = Int(buffer.frameLength)
        let channels = (0 ..< Int(buffer.format.channelCount)).map {
            Array(UnsafeBufferPointer(start: data[$0], count: count))
        }
        try self.init(channels: channels, sampleRate: file.processingFormat.sampleRate, chunkLimit: chunkLimit)
    }

    func readNextChunk(into buffer: AVAudioPCMBuffer, frameCount: AVAudioFrameCount) throws -> AVAudioFrameCount {
        guard let data = buffer.floatChannelData else { return 0 }

        let count = min(Int(frameCount), chunkLimit, channels[0].count - cursor)
        for (index, channel) in channels.enumerated() {
            channel.withUnsafeBufferPointer { source in
                guard let base = source.baseAddress else { return }
                data[index].update(from: base + cursor, count: count)
            }
        }
        cursor += count
        readCount += 1
        buffer.frameLength = AVAudioFrameCount(count)
        return AVAudioFrameCount(count)
    }

    /// The mean of the channels, summed in order.
    var mono: [Float] {
        (0 ..< channels[0].count).map { frame in
            channels.reduce(Float(0)) { $0 + $1[frame] } / Float(channels.count)
        }
    }
}

/// One consumer at a time, as every seekable source.
final class SeekableArrayPCMSource: ArrayPCMSource, SeekablePCMSource, @unchecked Sendable {
    var seeks: [AVAudioFramePosition] = []

    var framePosition: AVAudioFramePosition { AVAudioFramePosition(cursor) }

    func seek(toFrame frame: AVAudioFramePosition) throws {
        seeks.append(frame)
        cursor = min(Int(frame), channels[0].count)
    }
}
