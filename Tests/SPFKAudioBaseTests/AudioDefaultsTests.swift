
import AVFoundation
import Foundation
@testable import SPFKAudioBase
import SPFKBase
import SPFKTesting
import Testing

@Suite(.serialized, .tags(.file))
class AudioDefaultsTests {
    @Test func setters() async throws {
        #expect(AudioDefaults.shared.sampleRate == 48000)

        AudioDefaults.shared.update(systemFormat: AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!)
        #expect(AudioDefaults.shared.sampleRate == 44100)

        AudioDefaults.shared.update(enforceMinimumSampleRate: true)
        AudioDefaults.shared.update(systemFormat: AVAudioFormat(standardFormatWithSampleRate: 11025, channels: 2)!)
        #expect(AudioDefaults.shared.sampleRate == 44100)

        AudioDefaults.shared.update(enforceMinimumSampleRate: false)
        AudioDefaults.shared.update(minimumSampleRateSupported: 11025)
        AudioDefaults.shared.update(systemFormat: AVAudioFormat(standardFormatWithSampleRate: 11025, channels: 2)!)
        #expect(AudioDefaults.shared.sampleRate == 11025)

        AudioDefaults.shared.update(enforceMinimumSampleRate: true)
        AudioDefaults.shared.update(systemFormat: AVAudioFormat(standardFormatWithSampleRate: AudioDefaults.defaultFormat.sampleRate, channels: 2)!)
        #expect(AudioDefaults.shared.sampleRate == 48000)
    }

    @Test func systemFormatReadsBackWhatWasSetAndIgnoresARejectedUpdate() async throws {
        let defaults = AudioDefaults.shared
        let accepted = try #require(AVAudioFormat(standardFormatWithSampleRate: 96000, channels: 1))
        let rejected = try #require(AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 2))

        defaults.update(minimumSampleRateSupported: 44100)
        defaults.update(enforceMinimumSampleRate: true)

        defaults.update(systemFormat: accepted)
        #expect(defaults.systemFormat == accepted)

        defaults.update(systemFormat: rejected)
        #expect(defaults.systemFormat == accepted)

        defaults.update(enforceMinimumSampleRate: false)
        defaults.update(systemFormat: AudioDefaults.defaultFormat)
        #expect(defaults.systemFormat == AudioDefaults.defaultFormat)
    }
}
