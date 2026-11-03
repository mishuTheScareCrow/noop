import Foundation
import WhoopStore
import WhoopProtocol

// SignalQualityIndexer.swift — read raw streams, run pipeline, persist quality windows.

public enum SignalQualityIndexer {

    /// Recompute and persist quality windows for `[from, to]` (inclusive window starts).
    @discardableResult
    public static func refreshSignalQualityWindows(store: WhoopStore,
                                                   deviceId: String,
                                                   from: Int,
                                                   to: Int,
                                                   config: SignalQualityConfig = SignalQualityConfig()) async throws -> Int {
        let rrLimit = 500_000
        let hrLimit = 500_000
        let gravLimit = 200_000
        let rr = try await store.rrIntervals(deviceId: deviceId, from: from, to: to + config.epochSec, limit: rrLimit)
        let hr = try await store.hrSamples(deviceId: deviceId, from: from, to: to + config.epochSec, limit: hrLimit)
        let grav = try await store.gravitySamples(deviceId: deviceId, from: from, to: to + config.epochSec, limit: gravLimit)

        let windows = SignalQualityPipeline.computeWindows(
            rr: rr, hr: hr, gravity: grav,
            rangeStart: from, rangeEnd: to + config.epochSec,
            config: config
        )
        let now = Int(Date().timeIntervalSince1970)
        let persisted = windows.map {
            PersistedSignalQualityWindow(
                windowStartTs: $0.windowStartTs,
                epochSec: $0.epochSec,
                quality: $0.quality,
                artifactRatio: $0.artifactRatio,
                coverage: $0.coverage,
                motionState: $0.motionState.rawValue,
                nRrInput: $0.nRrInput,
                nRrArtifact: $0.nRrArtifact,
                algoVersion: $0.algoVersion,
                updatedAt: now
            )
        }
        return try await store.upsertSignalQualityWindows(persisted, deviceId: deviceId)
    }
}
