// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

import AVFAudio
import Foundation
import SPFKBase
import Testing

@testable import SPFKAudioBase

struct MonoPCMReaderTests {
    private static let left: [Float] = (0 ..< 5000).map { Float($0) / 5000 }
    private static let right: [Float] = (0 ..< 5000).map { 1 - Float($0) / 2500 }
    private static let third: [Float] = (0 ..< 5000).map { Float($0 % 7) * 0.1 }

    @Test func framesAreTheMeanOfTheChannels() async throws {
        let source = try ArrayPCMSource(channels: [Self.left, Self.right, Self.third], sampleRate: 48000)
        var reader = try MonoPCMReader(source: source)

        let samples = try await reader.samples(inFrames: 0 ..< 5000)

        #expect(samples == source.mono)
    }

    @Test func ascendingStretchesOfAForwardOnlySourceSkipWhatLiesBetween() async throws {
        let source = try ArrayPCMSource(channels: [Self.left, Self.right], sampleRate: 48000, chunkLimit: 300)
        var reader = try MonoPCMReader(source: source)

        let first = try await reader.samples(inFrames: 100 ..< 1100)
        let second = try await reader.samples(inFrames: 3000 ..< 3700)

        #expect(first == Array(source.mono[100 ..< 1100]))
        #expect(second == Array(source.mono[3000 ..< 3700]))
    }

    @Test func forwardOnlySourceCannotGoBack() async throws {
        let source = try ArrayPCMSource(channels: [Self.left], sampleRate: 48000)
        var reader = try MonoPCMReader(source: source)
        _ = try await reader.samples(inFrames: 2000 ..< 2500)

        await #expect(throws: MonoPCMReaderError.cannotRewind(to: 100, from: 2500)) {
            _ = try await reader.samples(inFrames: 100 ..< 200)
        }
    }

    @Test func seekableSourceIsMovedRatherThanReadThrough() async throws {
        let source = try SeekableArrayPCMSource(channels: [Self.left, Self.right], sampleRate: 48000)
        var reader = try MonoPCMReader(source: source)

        let late = try await reader.samples(inFrames: 4000 ..< 4500)
        let early = try await reader.samples(inFrames: 10 ..< 20)
        let next = try await reader.samples(inFrames: 20 ..< 30)

        #expect(late == Array(source.mono[4000 ..< 4500]))
        #expect(early == Array(source.mono[10 ..< 20]))
        #expect(next == Array(source.mono[20 ..< 30]))
        #expect(source.seeks == [4000, 10])
        #expect(source.readCount == 3)
    }

    @Test func stretchPastTheEndStopsWhereTheSourceDoes() async throws {
        let source = try ArrayPCMSource(channels: [Self.left], sampleRate: 48000)
        var reader = try MonoPCMReader(source: source)

        let tail = try await reader.samples(inFrames: 4900 ..< .max)
        let beyond = try await reader.samples(inFrames: 6000 ..< 7000)

        #expect(tail == Array(Self.left[4900...]))
        #expect(beyond.isEmpty)
    }
}
