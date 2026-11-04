import Foundation
import WhoopProtocol

/// Hybrid step count and cadence from gravity magnitude (band-pass + adaptive peaks when dense enough),
/// with fallbacks to @57 counter or motion-calibrated estimates.
///
/// Band-pass peak detection follows standard accelerometry pedometer practice (magnitude of acceleration,
/// locomotion band ~0.5–3 Hz). Validated on synthetic sinusoidal walk/run fixtures in unit tests.
/// WHOOP does not persist raw high-rate IMU; when gravity samples are sparse, peaks are not claimed.
///
/// Pure / headless — no I/O. APPROXIMATE, not clinical step count.
public enum ActivityPedometer {

    public static let ALGO_VERSION = 1

    /// Median sample interval must be at or below this to attempt peak-based counting.
    public static let maxMedianIntervalS = 2.0
    public static let maxCadenceSpm = 220.0
    public static let minPeaksForCadence = 8
    public static let cadenceConfidenceThreshold = 0.35
    public static let peakSigmaK = 1.35
    public static let maxStepDelta = 512

    public enum StepsMethod: String, Sendable, Equatable {
        case bandpassPeaks = "bandpass_peaks"
        case fallbackCounter = "fallback_counter"
        case fallbackMotionEstimate = "fallback_motion_estimate"
        case withheld = "withheld"
    }

    public struct PeakResult: Equatable, Sendable {
        public let stepCount: Int
        public let cadenceSpm: Double?
        public let peakConfidence: Double
        public let durationS: Double
    }

    public struct DayStepsResult: Equatable, Sendable {
        public let steps: Int?
        public let stepsSource: String
        public let stepsQuality: Double
        public let cadenceSpm: Double?
        public let cadenceQuality: Double
        public let method: StepsMethod
    }

    // MARK: - @57 counter (mirrors AnalyticsEngine additive total)

    public static func sumWrapAwareCounter(_ samples: [StepSample], ticksPerStep: Double) -> Int? {
        let sorted = samples.sorted { $0.ts < $1.ts }
        guard sorted.count >= 2 else { return nil }
        var total = 0
        for i in 1..<sorted.count {
            let delta = (sorted[i].counter - sorted[i - 1].counter) & 0xFFFF
            if delta >= 1 && delta < maxStepDelta { total += delta }
        }
        guard total > 0 else { return nil }
        let scaled = Int((Double(total) / max(ticksPerStep, 0.5)).rounded())
        return scaled > 0 ? scaled : nil
    }

    // MARK: - Magnitude + resample

    static func magnitudes(_ gravity: [GravitySample]) -> [(ts: Int, mag: Double)] {
        gravity.map { s in
            let m = sqrt(s.x * s.x + s.y * s.y + s.z * s.z)
            let v = m.isFinite && m > 0 ? m : 1.0
            return (s.ts, v)
        }.sorted { $0.ts < $1.ts }
    }

    static func medianIntervalS(_ series: [(ts: Int, mag: Double)]) -> Double? {
        guard series.count >= 2 else { return nil }
        var gaps: [Double] = []
        gaps.reserveCapacity(series.count - 1)
        for i in 1..<series.count {
            let g = Double(series[i].ts - series[i - 1].ts)
            if g > 0 { gaps.append(g) }
        }
        guard !gaps.isEmpty else { return nil }
        gaps.sort()
        return gaps[gaps.count / 2]
    }

    static func resampleUniform(_ series: [(ts: Int, mag: Double)], dt: Double) -> [Double] {
        guard series.count >= 2, dt > 0 else { return series.map(\.mag) }
        let t0 = series[0].ts
        let t1 = series[series.count - 1].ts
        let n = max(2, Int((Double(t1 - t0) / dt).rounded()) + 1)
        var out = [Double]()
        out.reserveCapacity(n)
        var j = 0
        for i in 0..<n {
            let t = Double(t0) + Double(i) * dt
            while j + 1 < series.count && Double(series[j + 1].ts) < t { j += 1 }
            if j + 1 >= series.count {
                out.append(series[series.count - 1].mag)
            } else {
                let tLo = Double(series[j].ts)
                let tHi = Double(series[j + 1].ts)
                let frac = tHi > tLo ? (t - tLo) / (tHi - tLo) : 0
                out.append(series[j].mag + frac * (series[j + 1].mag - series[j].mag))
            }
        }
        return out
    }

    /// Simple IIR band-pass: high-pass (remove DC) + low-pass (~3 Hz at `fs`).
    static func bandPass(_ x: [Double], fs: Double) -> [Double] {
        guard x.count >= 3, fs > 0 else { return x }
        let hpAlpha = min(0.995, max(0.85, 1.0 - 2.0 * .pi * 0.4 / fs))
        var hp = [Double]()
        hp.reserveCapacity(x.count)
        var prev = x[0]
        hp.append(0)
        for i in 1..<x.count {
            let y = hpAlpha * (hp[i - 1] + x[i] - prev)
            hp.append(y)
            prev = x[i]
        }
        let win = max(1, Int((fs / 3.5).rounded()))
        var lp = [Double](repeating: 0, count: hp.count)
        for i in hp.indices {
            var sum = 0.0
            var c = 0
            for k in max(0, i - win)...min(hp.count - 1, i + win) {
                sum += hp[k]; c += 1
            }
            lp[i] = sum / Double(c)
        }
        return lp
    }

    /// Adaptive peak picking on band-passed magnitude.
    public static func detectPeaks(magnitudes uniform: [Double], fs: Double, durationS: Double) -> PeakResult? {
        guard uniform.count >= 10, fs > 0, durationS > 0 else { return nil }
        let filtered = bandPass(uniform, fs: fs)
        let minGap = Int((60.0 / maxCadenceSpm * fs).rounded())
        let win = max(5, Int((0.8 * fs).rounded()))
        var peaks: [Int] = []
        for i in 1..<(filtered.count - 1) {
            let lo = max(0, i - win)
            let hi = min(filtered.count, i + win + 1)
            let slice = filtered[lo..<hi]
            let mean = slice.reduce(0, +) / Double(slice.count)
            var varSum = 0.0
            for v in slice { varSum += (v - mean) * (v - mean) }
            let std = sqrt(varSum / Double(slice.count))
            let thr = mean + peakSigmaK * std
            if filtered[i] > thr && filtered[i] > filtered[i - 1] && filtered[i] >= filtered[i + 1] {
                if let last = peaks.last, i - last < minGap { continue }
                peaks.append(i)
            }
        }
        guard peaks.count >= 2 else {
            return PeakResult(stepCount: max(0, peaks.count), cadenceSpm: nil,
                              peakConfidence: 0.1, durationS: durationS)
        }
        let steps = peaks.count
        let cadence = Double(steps) / durationS * 60.0
        let conf = min(1.0, Double(steps) / 40.0) * min(1.0, fs / 8.0)
        return PeakResult(stepCount: steps, cadenceSpm: cadence, peakConfidence: conf, durationS: durationS)
    }

    /// Peak pipeline on raw gravity samples (single contiguous window).
    public static func peaksFromGravity(_ gravity: [GravitySample]) -> PeakResult? {
        let series = magnitudes(gravity)
        guard let dt = medianIntervalS(series), dt <= maxMedianIntervalS else { return nil }
        let fs = 1.0 / dt
        let uniform = resampleUniform(series, dt: dt)
        let durationS = Double(series.last!.ts - series.first!.ts)
        guard durationS >= 30 else { return nil }
        return detectPeaks(magnitudes: uniform, fs: fs, durationS: durationS)
    }

    /// Synthetic test helper: sinusoidal magnitude at `freqHz` for `durationS` at `fs`.
    public static func syntheticMagnitudeSeries(freqHz: Double, durationS: Double, fs: Double,
                                                noise: Double = 0.02) -> [Double] {
        let n = Int(durationS * fs)
        var out = [Double]()
        out.reserveCapacity(n)
        for i in 0..<n {
            let t = Double(i) / fs
            let base = 1.0 + 0.15 * sin(2 * .pi * freqHz * t)
            let nudge = noise * sin(Double(i) * 1.7)
            out.append(base + nudge)
        }
        return out
    }

    public struct DayEstimateInput: Sendable {
        public let gravity: [GravitySample]
        public let stepSamples: [StepSample]
        public let motionIntensity: Double?
        public let motionEstimateSteps: Int?
        public let motionEstimateQuality: Double
        public let ticksPerStep: Double

        public init(gravity: [GravitySample], stepSamples: [StepSample],
                    motionIntensity: Double?, motionEstimateSteps: Int?,
                    motionEstimateQuality: Double, ticksPerStep: Double) {
            self.gravity = gravity; self.stepSamples = stepSamples
            self.motionIntensity = motionIntensity; self.motionEstimateSteps = motionEstimateSteps
            self.motionEstimateQuality = motionEstimateQuality; self.ticksPerStep = ticksPerStep
        }
    }

    public static func estimateDay(_ input: DayEstimateInput) -> DayStepsResult {
        if let peak = peaksFromGravity(input.gravity), peak.stepCount > 0 {
            let cadQ = (peak.peakConfidence >= cadenceConfidenceThreshold && peak.cadenceSpm != nil) ? peak.peakConfidence : 0
            return DayStepsResult(
                steps: peak.stepCount, stepsSource: StepsMethod.bandpassPeaks.rawValue,
                stepsQuality: peak.peakConfidence,
                cadenceSpm: peak.cadenceSpm, cadenceQuality: cadQ,
                method: .bandpassPeaks)
        }
        if let counter = sumWrapAwareCounter(input.stepSamples, ticksPerStep: input.ticksPerStep) {
            return DayStepsResult(
                steps: counter, stepsSource: StepsMethod.fallbackCounter.rawValue,
                stepsQuality: 0.55, cadenceSpm: nil, cadenceQuality: 0,
                method: .fallbackCounter)
        }
        if let est = input.motionEstimateSteps, est > 0 {
            return DayStepsResult(
                steps: est, stepsSource: StepsMethod.fallbackMotionEstimate.rawValue,
                stepsQuality: input.motionEstimateQuality,
                cadenceSpm: nil, cadenceQuality: 0,
                method: .fallbackMotionEstimate)
        }
        return DayStepsResult(steps: nil, stepsSource: StepsMethod.withheld.rawValue,
                              stepsQuality: 0, cadenceSpm: nil, cadenceQuality: 0,
                              method: .withheld)
    }
}
