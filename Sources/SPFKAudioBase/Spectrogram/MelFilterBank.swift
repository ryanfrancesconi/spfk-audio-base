// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi/spfk-audio-base

import Foundation

/// Triangular mel bands over the bins of a power spectrum, on Slaney's scale.
enum MelFilterBank {
    private static let linearStep = 200.0 / 3.0
    private static let logStart = 1000.0
    private static let logStartMel = 15.0
    private static let logStep = log(6.4) / 27.0

    static func mel(fromHertz frequency: Double) -> Double {
        frequency >= logStart
            ? logStartMel + log(frequency / logStart) / logStep
            : frequency / linearStep
    }

    static func hertz(fromMel mel: Double) -> Double {
        mel >= logStartMel
            ? logStart * exp(logStep * (mel - logStartMel))
            : linearStep * mel
    }

    /// `bandCount` rows of `binCount` weights. Bin `k` sits at `k * nyquist / (binCount - 1)`,
    /// with the Nyquist frequency rounded down to a whole number of Hz.
    static func weights(
        bandCount: Int,
        binCount: Int,
        sampleRate: Double,
        minimumFrequency: Double,
        maximumFrequency: Double
    ) -> [Double] {
        let melMinimum = mel(fromHertz: minimumFrequency)
        let melMaximum = mel(fromHertz: maximumFrequency)
        let edges = (0 ..< bandCount + 2).map { index in
            hertz(fromMel: melMinimum + (melMaximum - melMinimum) * Double(index) / Double(bandCount + 1))
        }

        let nyquist = (sampleRate / 2).rounded(.down)
        var weights = [Double](repeating: 0, count: bandCount * binCount)

        for band in 0 ..< bandCount {
            let lower = edges[band], center = edges[band + 1], upper = edges[band + 2]
            let normalization = 2 / (upper - lower)

            for bin in 0 ..< binCount {
                let frequency = nyquist * Double(bin) / Double(binCount - 1)
                let rising = (frequency - lower) / (center - lower)
                let falling = (upper - frequency) / (upper - center)
                weights[band * binCount + bin] = max(0, min(rising, falling)) * normalization
            }
        }
        return weights
    }
}
