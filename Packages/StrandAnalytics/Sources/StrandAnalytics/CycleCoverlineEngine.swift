import Foundation

// CycleCoverlineEngine — documented BBT-style coverline + 3 consecutive nights above coverline.
//
// Coverline: mean of the lowest `coverlineLowNights` (6) temperatures among the prior
// `coverlineLookback` (10) follicular nights, minus `coverlineOffsetC` (0.05 °C). Standard
// fertility-awareness texts describe a similar rule (e.g. Weschler, Taking Charge of Your Fertility).
//
// Awareness only — not contraception, not a diagnosis.

public enum CycleCoverlineEngine {

    public static let ALGO_VERSION = 1
    public static let coverlineLowNights = 6
    public static let coverlineLookback = 10
    public static let coverlineOffsetC = 0.05
    public static let consecutiveAbove = 3
    public static let minNights = 10

    public struct NightTemp: Equatable, Sendable {
        public let day: String
        /// Nightly skin-temperature deviation (°C) or absolute offset — caller supplies consistent units.
        public let tempC: Double?
        public init(day: String, tempC: Double?) {
            self.day = day; self.tempC = tempC
        }
    }

    public struct Result: Equatable, Sendable {
        public let shiftDetected: Bool
        public let coverlineC: Double?
        public let consecutiveAboveCount: Int
        public let quality: Double

        public init(shiftDetected: Bool, coverlineC: Double?, consecutiveAboveCount: Int, quality: Double) {
            self.shiftDetected = shiftDetected
            self.coverlineC = coverlineC
            self.consecutiveAboveCount = consecutiveAboveCount
            self.quality = quality
        }
    }

    /// Compute coverline from nights BEFORE `index` (exclusive).
    public static func coverline(beforeIndex index: Int, nights: [NightTemp]) -> Double? {
        guard index > 0 else { return nil }
        let prior = nights.prefix(index).suffix(coverlineLookback).compactMap(\.tempC)
        guard prior.count >= minNights else { return nil }
        let sorted = prior.sorted()
        let lows = sorted.prefix(coverlineLowNights)
        guard !lows.isEmpty else { return nil }
        let mean = lows.reduce(0, +) / Double(lows.count)
        return mean - coverlineOffsetC
    }

    /// Evaluate shift detection ending at the last night in `nights`.
    public static func evaluate(nights: [NightTemp]) -> Result {
        guard let lastIdx = nights.indices.last else {
            return Result(shiftDetected: false, coverlineC: nil, consecutiveAboveCount: 0, quality: 0)
        }
        guard let line = coverline(beforeIndex: lastIdx, nights: nights) else {
            return Result(shiftDetected: false, coverlineC: nil, consecutiveAboveCount: 0, quality: 0.2)
        }
        var streak = 0
        for i in stride(from: lastIdx, through: max(0, lastIdx - consecutiveAbove + 1), by: -1) {
            guard let t = nights[i].tempC, t > line else { streak = 0; break }
            streak += 1
        }
        let shift = streak >= consecutiveAbove
        let usable = nights.compactMap(\.tempC).count
        let quality = min(1, Double(usable) / Double(max(minNights, coverlineLookback)))
        return Result(shiftDetected: shift, coverlineC: line, consecutiveAboveCount: streak, quality: quality)
    }
}
