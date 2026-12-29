// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

import Foundation

/// How a container stores markers. Every marker read and write dispatches on
/// ``AudioFileType/markerStorage``, so each format's mechanism is stated once.
public enum MarkerStorage: Sendable, Hashable {
    /// `cue ` and `LIST`/`adtl` chunks: WAV, RF64, BW64.
    case riffCues
    /// The `MARK` chunk: AIFF and AIFF-C.
    case aiffMarks
    /// ID3v2 `CHAP` frames.
    case id3Chapters
    /// A QuickTime chapter track, with Nero `chpl` read as a fallback.
    case mp4Chapters
    /// Vorbis comment `CHAPTERnnn` fields.
    case xiphChapters
    /// `mark`, `regn` and `strg` chunks: CAF.
    case cafMarkers
    /// Core Audio's marker list, which a metadata save does not write.
    case coreAudio

    /// The most markers the format can hold and read back; nil when its count field sets no
    /// practical limit.
    public var maximumMarkerCount: Int? {
        switch self {
        // ID3v2 `CTOC` stores its entry count in one byte.
        case .id3Chapters: 255
        // `CHAPTER000` to `CHAPTER999`.
        case .xiphChapters: 1000
        // `MARK` stores its count and each marker ID as a signed 16-bit value.
        case .aiffMarks: 32767
        case .riffCues, .mp4Chapters, .cafMarkers, .coreAudio: nil
        }
    }
}

extension AudioFileType {
    /// Where this container keeps markers; nil when it has nowhere to (an ADTS `.aac` among them).
    public var markerStorage: MarkerStorage? {
        switch self {
        case .wav: .riffCues
        case .aiff, .aifc: .aiffMarks
        case .mp3: .id3Chapters
        case .m4a, .m4b, .m4v, .mov, .mp4: .mp4Chapters
        case .flac, .ogg, .opus: .xiphChapters
        case .caf: .cafMarkers
        case .w64: .coreAudio
        case .aac, .au, .mka, .mkv, .mxf, .snd, .ts, .webm: nil
        }
    }
}
