package com.noop.analytics

import com.noop.data.SignalQualityWindowRow
import com.noop.data.WhoopRepository

object SignalQualityIndexer {
    suspend fun refreshSignalQualityWindows(
        repo: WhoopRepository,
        deviceId: String,
        from: Long,
        to: Long,
        config: SignalQualityConfig = SignalQualityConfig(),
    ): Int {
        val rr = repo.rrIntervals(deviceId, from, to + config.epochSec, limit = 500_000)
        val hr = repo.hrSamples(deviceId, from, to + config.epochSec, limit = 500_000)
        val grav = repo.gravitySamples(deviceId, from, to + config.epochSec, limit = 200_000)
        val windows = SignalQualityPipeline.computeWindows(
            rr, hr, grav, from, to + config.epochSec, config,
        )
        val now = System.currentTimeMillis() / 1000L
        val rows = windows.map {
            SignalQualityWindowRow(
                deviceId = deviceId,
                windowStartTs = it.windowStartTs,
                epochSec = it.epochSec,
                quality = it.quality,
                artifactRatio = it.artifactRatio,
                coverage = it.coverage,
                motionState = it.motionState.code,
                nRrInput = it.nRrInput,
                nRrArtifact = it.nRrArtifact,
                algoVersion = it.algoVersion,
                updatedAt = now,
            )
        }
        if (rows.isEmpty()) return 0
        repo.upsertSignalQualityWindows(rows)
        return rows.size
    }
}
