package com.noop.analytics

import com.noop.data.NightlyMetricRow
import com.noop.data.WhoopRepository
import com.noop.protocol.DeviceFamily

object NightlyPhysiologyIndexer {

    suspend fun refreshNightlyMetric(
        repo: WhoopRepository,
        deviceId: String,
        day: String,
        nightStartTs: Long,
        nightEndTs: Long,
        skinTempBaseline: BaselineState? = null,
        skinTempFamily: DeviceFamily = DeviceFamily.WHOOP5,
        config: NightlyPhysiologyConfig = NightlyPhysiologyConfig(),
    ): NightlyPhysiologyResult {
        val limit = 500_000
        val hr = repo.hrSamples(deviceId, nightStartTs, nightEndTs, limit)
        val rr = repo.rrIntervals(deviceId, nightStartTs, nightEndTs, limit)
        val skin = repo.skinTempSamples(deviceId, nightStartTs, nightEndTs, limit)
        val spo2 = repo.spo2Samples(deviceId, nightStartTs, nightEndTs, limit)
        val resp = repo.respSamples(deviceId, nightStartTs, nightEndTs, limit)
        val qFrom = signalQualityWindowStart(nightStartTs)
        val persistedQ = repo.signalQualityWindows(deviceId, qFrom, nightEndTs)
        val qualityWindows = persistedQ.map { row ->
            SignalQualityWindow(
                windowStartTs = row.windowStartTs,
                epochSec = row.epochSec,
                quality = row.quality,
                artifactRatio = row.artifactRatio,
                coverage = row.coverage,
                motionState = MotionState.fromCode(row.motionState),
                nRrInput = row.nRrInput,
                nRrArtifact = row.nRrArtifact,
                algoVersion = row.algoVersion,
            )
        }
        val input = NightlyPhysiologyInput(
            day = day,
            nightStartTs = nightStartTs,
            nightEndTs = nightEndTs,
            hr = hr,
            rr = rr,
            skinTemp = skin,
            spo2 = spo2,
            resp = resp,
            qualityWindows = qualityWindows,
            skinTempBaseline = skinTempBaseline,
            skinTempFamily = skinTempFamily,
            config = config,
        )
        val result = NightlyPhysiologyComputer.compute(input)
        val now = System.currentTimeMillis() / 1000L
        repo.upsertNightlyMetric(
            NightlyMetricRow(
                deviceId = deviceId,
                day = result.day,
                nightStartTs = result.nightStartTs,
                nightEndTs = result.nightEndTs,
                restingHrBpm = result.restingHrBpm,
                restingHrMethod = result.restingHrMethod?.wire,
                lnRmssd = result.lnRmssd,
                sdnn = result.sdnn,
                pnn50 = result.pnn50,
                sd1 = result.sd1,
                sd2 = result.sd2,
                lfPower = result.lfPower,
                hfPower = result.hfPower,
                lfHf = result.lfHf,
                respRateBpm = result.respRateBpm,
                respConfidence = result.respConfidence,
                skinTempMeanC = result.skinTempMeanC,
                skinTempDevC = result.skinTempDevC,
                spo2RatioMean = result.spo2RatioMean,
                spo2RatioMin = result.spo2RatioMin,
                spo2DesatEvents = result.spo2DesatEvents,
                aggregateQuality = result.aggregateQuality,
                nCleanBins = result.nCleanBins,
                suppressedMetrics = result.suppressed.rawValue,
                algoVersion = result.algoVersion,
                updatedAt = now,
            ),
        )
        return result
    }
}
