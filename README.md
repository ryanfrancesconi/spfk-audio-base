# SPFKAudioBase
[![Version](https://img.shields.io/github/v/tag/ryanfrancesconi/spfk-audio-base)](https://github.com/ryanfrancesconi/spfk-audio-base/tags)
[![Swift](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fryanfrancesconi%2Fspfk-audio-base%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/ryanfrancesconi/spfk-audio-base)
[![Platforms](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fryanfrancesconi%2Fspfk-audio-base%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/ryanfrancesconi/spfk-audio-base)

Shared types and extensions for the Spongefork audio packages.

## Features

- `AudioFileType`: audio file formats and what each can store
- Musical values: `Bpm`, `TimeSignature` and `MusicalKeyValue`
- `LoudnessDescription` for loudness results
- `AudioEditDescription`: a pending edit (trim, channels, reverse, normalize, fade, time and pitch)
- `ParameterCurve` automation curves and `TimelineMapping`
- `AudioFormatConverterOptions` and `AudioUnitChainState`
- AVFoundation extensions
- `SPFKAudioBaseC`: fade taper and curve evaluation in C, for use on the render thread
- A log-mel spectrogram analyzer, and mono stretches read from any PCM source (`MonoPCMReader`)
- `SequentialPCMSource`: decoded PCM read front to back, for audio `AVAudioFile` cannot open

## Concurrency

Swift 6 language mode with strict concurrency checking. `AudioDefaults` is an actor;
`unsafeSystemFormat` mirrors its system format for synchronous reads that cannot await. A
`SeekablePCMSource` is `Sendable` so a player can hand it to a feed task, but it holds a file
position and must be driven from one task at a time. `SpectrogramAnalyzer` is read-only after init
and may be shared across tasks. The scanners and `MonoPCMReader` check cancellation between chunks.

## Notes

- `AudioFileType` includes `.mka`, `.mkv` and `.webm`, which AVFoundation cannot open. Check
  `isMatroska` before any AVFoundation read.

## About

[Spongefork](https://spongefork.com) is a small software studio in Portland, Oregon. Founded in [1999](https://spongefork.com/history/) by musician and developer [Ryan Francesconi](https://ryanfrancesconi.com/), Spongefork began as a live audio improvisation instrument of the same name. From 2026, it returns as a home for media tools and experiments for anyone curating collections of sound, photos or video. Alongside the apps, Spongefork shares open source components on [GitHub](https://github.com/ryanfrancesconi).
