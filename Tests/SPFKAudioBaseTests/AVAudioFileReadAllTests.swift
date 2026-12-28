// Copyright Ryan Francesconi. All Rights Reserved.

import AVFoundation
import Foundation
@testable import SPFKAudioBase
import SPFKBase
import SPFKBaseTesting
import SPFKTesting
import Testing

/// Whole reads of a mono 32-bit float file, which one `read(into:frameCount:)` returns short.
@Suite(.tags(.file))
final class AVAudioFileReadAllTests: BinTestCase {
    private static let frameCount = 1_323_000

    /// The value of each frame of the ramp, exact in a `Float`, so a missing or repeated frame shows.
    private static func sample(at frame: Int) -> Float {
        Float(frame) / Float(1 << 21)
    }

    private func makeRamp() throws -> URL {
        deleteBinOnExit = true
        let url = bin.appendingPathComponent("ramp.wav")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Self.frameCount)))
        let data = try #require(buffer.floatChannelData)
        for frame in 0 ..< Self.frameCount { data[0][frame] = Self.sample(at: frame) }
        buffer.frameLength = buffer.frameCapacity
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        return url
    }

    /// The first frame of `buffer` that is not the ramp from `start`.
    private func firstWrongFrame(in buffer: AVAudioPCMBuffer, from start: Int) throws -> Int? {
        let data = try #require(buffer.floatChannelData)
        return (0 ..< Int(buffer.frameLength)).first { data[0][$0] != Self.sample(at: start + $0) }
    }

    @Test(arguments: [0, 1_060_856])
    func readsEveryFrameFromAPosition(start: Int) throws {
        let file = try AVAudioFile(forReading: makeRamp())
        let wanted = AVAudioFrameCount(Self.frameCount - start)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: wanted))

        file.framePosition = AVAudioFramePosition(start)
        try file.readAll(into: buffer, frameCount: wanted)

        #expect(buffer.frameLength == wanted)
        #expect(try firstWrongFrame(in: buffer, from: start) == nil)
    }

    @Test func stopsAtTheEndOfTheFile() throws {
        let file = try AVAudioFile(forReading: makeRamp())
        let start = Self.frameCount - 50000
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 100_000))

        file.framePosition = AVAudioFramePosition(start)
        try file.readAll(into: buffer, frameCount: 100_000)

        #expect(buffer.frameLength == 50000)
        #expect(try firstWrongFrame(in: buffer, from: start) == nil)
    }
}
