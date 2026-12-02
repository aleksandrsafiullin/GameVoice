import Foundation

// MARK: - Apple AVSpeech rate mapping (pure)
//
// UI shows a multiplier like Google (0.5×–2.0×) where 1.0× ==
// `AVSpeechUtteranceDefaultSpeechRate`. AVSpeech's rate scale is not linear
// with perceived speed and is anchored at a mid-range default, so we map
// piecewise between min↔default and default↔max.

public enum AppleSpeechRate {
    /// Slider range shared with Google Cloud speaking-rate UI.
    public static let multiplierRange: ClosedRange<Double> = 0.5...2.0
    public static let defaultMultiplier: Double = 1.0

    /// Map a UI multiplier to an `AVSpeechUtterance.rate` value.
    ///
    /// - Parameters:
    ///   - multiplier: Desired speed vs default (`1.0` = default). Clamped to
    ///     `multiplierRange`.
    ///   - minimum: `AVSpeechUtteranceMinimumSpeechRate`
    ///   - defaultRate: `AVSpeechUtteranceDefaultSpeechRate`
    ///   - maximum: `AVSpeechUtteranceMaximumSpeechRate`
    /// - Returns: Rate suitable for `AVSpeechUtterance.rate`, clamped to
    ///   `[minimum, maximum]`.
    public static func utteranceRate(
        multiplier: Double,
        minimum: Float,
        defaultRate: Float,
        maximum: Float
    ) -> Float {
        let lo = Double(Swift.min(minimum, maximum))
        let hi = Double(Swift.max(minimum, maximum))
        let mid = Double(Swift.min(hi, Swift.max(lo, defaultRate)))

        let m = Swift.min(
            Swift.max(multiplier, multiplierRange.lowerBound),
            multiplierRange.upperBound
        )

        let mapped: Double
        if m <= defaultMultiplier {
            // 0.5× → minimum, 1.0× → default
            let span = defaultMultiplier - multiplierRange.lowerBound // 0.5
            let t = span > 0 ? (m - multiplierRange.lowerBound) / span : 1
            mapped = lo + t * (mid - lo)
        } else {
            // 1.0× → default, 2.0× → maximum
            let span = multiplierRange.upperBound - defaultMultiplier // 1.0
            let t = span > 0 ? (m - defaultMultiplier) / span : 0
            mapped = mid + t * (hi - mid)
        }

        return Float(Swift.min(hi, Swift.max(lo, mapped)))
    }
}
