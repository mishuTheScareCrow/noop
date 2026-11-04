import Foundation

// TimeSeriesForecast — short-horizon point estimate with uncertainty band.
//
// Method: ARIMA(1,0,1)-style one-step forecast on the last N daily values:
//   y_t = φ y_{t-1} + ε_t + θ ε_{t-1}
// fitted by conditional least squares on the trailing window (max 60 days).
// Band = 1.96 × residual RMSE (normal approximation). Labelled `isEstimate` in UI.
//
// Returns nil when history < minHistoryDays or variance is zero.

public enum TimeSeriesForecast {
    public static let ALGO_VERSION = "ts-forecast-arima101-v1"
    public static let minHistoryDays = 21
    public static let fitWindowDays = 60

    public struct Estimate: Equatable, Sendable {
        public let point: Double
        public let low: Double
        public let high: Double
        public let horizonDays: Int
        public let historyDays: Int
        public let quality: Double
        public let isEstimate: Bool
        public let algoVersion: String

        public init(point: Double, low: Double, high: Double, horizonDays: Int,
                    historyDays: Int, quality: Double, isEstimate: Bool = true,
                    algoVersion: String = TimeSeriesForecast.ALGO_VERSION) {
            self.point = point
            self.low = low
            self.high = high
            self.horizonDays = horizonDays
            self.historyDays = historyDays
            self.quality = quality
            self.isEstimate = isEstimate
            self.algoVersion = algoVersion
        }
    }

    /// One-step-ahead forecast from a day-keyed series (values need not be sorted).
    public static func oneStep(valuesByDay: [String: Double],
                               horizonDays: Int = 1) -> Estimate? {
        let sorted = valuesByDay.keys.sorted().compactMap { d -> Double? in
            guard let v = valuesByDay[d], v.isFinite else { return nil }
            return v
        }
        guard sorted.count >= minHistoryDays else { return nil }
        let y = Array(sorted.suffix(fitWindowDays))
        guard let (phi, theta, sigma) = fitARIMA101(y) else { return nil }
        let last = y[y.count - 1]
        let prev = y.count >= 2 ? y[y.count - 2] : last
        let epsLast = last - (phi * prev) // crude last innovation
        let forecast = phi * last + theta * epsLast
        let band = max(1.0, 1.96 * sigma)
        let q = min(1.0, Double(y.count) / Double(fitWindowDays))
        return Estimate(point: forecast, low: forecast - band, high: forecast + band,
                        horizonDays: horizonDays, historyDays: y.count, quality: q)
    }

    /// Conditional LS fit for AR(1)+MA(1) on a univariate series; returns (φ, θ, σ).
    static func fitARIMA101(_ y: [Double]) -> (Double, Double, Double)? {
        guard y.count >= minHistoryDays else { return nil }
        var bestPhi = 0.5
        var bestTheta = 0.0
        var bestSSE = Double.greatestFiniteMagnitude
        let phis = stride(from: -0.95, through: 0.95, by: 0.05)
        let thetas = stride(from: -0.95, through: 0.95, by: 0.1)
        for phi in phis {
            for theta in thetas {
                let sse = arima101SSE(y, phi: phi, theta: theta)
                if sse < bestSSE {
                    bestSSE = sse
                    bestPhi = phi
                    bestTheta = theta
                }
            }
        }
        guard bestSSE.isFinite, bestSSE > 0 else { return nil }
        let sigma = sqrt(bestSSE / Double(max(1, y.count - 2)))
        return (bestPhi, bestTheta, sigma)
    }

    static func arima101SSE(_ y: [Double], phi: Double, theta: Double) -> Double {
        guard y.count >= 2 else { return Double.greatestFiniteMagnitude }
        var eps = 0.0
        var sse = 0.0
        for t in 1..<y.count {
            let pred = phi * y[t - 1] + theta * eps
            let err = y[t] - pred
            sse += err * err
            eps = err
        }
        return sse
    }
}
