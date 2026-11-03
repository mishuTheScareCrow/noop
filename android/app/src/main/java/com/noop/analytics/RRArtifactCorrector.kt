package com.noop.analytics

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Lipponen & Tarvainen (2019) R-R artifact detection/correction. Swift twin: RRArtifactCorrector.swift
 */
object RRArtifactCorrector {
    const val ALGO_VERSION = 1
    const val RR_MIN_MS = 300.0
    const val RR_MAX_MS = 2000.0
    const val C1 = 0.13
    const val C2 = 0.17
    const val ALPHA = 5.2
    const val WINDOW_WIDTH = 91
    const val MEDFILT_ORDER = 11

    data class Detection(
        val ectopic: List<Int>,
        val missed: List<Int>,
        val extra: List<Int>,
        val longShort: List<Int>,
    ) {
        val allArtifactIndices: Set<Int> get() = (ectopic + missed + extra + longShort).toSet()
    }

    data class Result(
        val correctedRR: List<Double>,
        val inputLabels: List<RRBeatLabel>,
        val nInput: Int,
        val nArtifact: Int,
    ) {
        val artifactRatio: Double get() = if (nInput > 0) nArtifact.toDouble() / nInput else 0.0
    }

    private data class IndexedRR(var indices: MutableList<Int>, var values: MutableList<Double>)

    fun detect(rrMs: List<Double>, c1: Double = C1, c2: Double = C2, alpha: Double = ALPHA): Detection {
        val rr = rrMs.map { it / 1000.0 }
        if (rr.size < 3) return Detection(emptyList(), emptyList(), emptyList(), emptyList())
        val rrSec = prepareRR(rr.toMutableList())
        val drrs = prepareDRR(rrSec).toMutableList()
        val th1 = computeThreshold(drrs.map { abs(it) }, alpha, WINDOW_WIDTH)
        for (i in drrs.indices) if (th1[i] > 0) drrs[i] /= th1[i]
        val s12 = castS12(drrs)
        val s22 = castS22(drrs)
        val medRR = rollingMedian(rrSec, MEDFILT_ORDER)
        val mrrs = rrSec.mapIndexed { i, v -> v - medRR[i] }.toMutableList()
        for (i in mrrs.indices) if (mrrs[i] < 0) mrrs[i] *= 2.0
        val th2 = computeThreshold(mrrs.map { abs(it) }, alpha, WINDOW_WIDTH)
        for (i in mrrs.indices) if (th2[i] > 0) mrrs[i] /= th2[i]

        val ectopic = mutableListOf<Int>()
        val missed = mutableListOf<Int>()
        val extra = mutableListOf<Int>()
        val longShort = mutableListOf<Int>()
        var i = 0
        while (i < rrSec.size - 2) {
            if (abs(drrs[i]) <= 1.0) { i++; continue }
            val eq1 = drrs[i] > 1 && s12[i] < (-c1 * drrs[i] - c2)
            val eq2 = drrs[i] < -1 && s12[i] > (-c1 * drrs[i] + c2)
            if (eq1 || eq2) { ectopic.add(i); i++; continue }
            if (!(abs(drrs[i]) > 1 || abs(mrrs[i]) > 3)) { i++; continue }
            val candidates = mutableListOf(i)
            if (abs(drrs[i + 1]) < abs(drrs[i + 2])) candidates.add(i + 1)
            var advanced = false
            for (j in candidates) {
                val eq3 = drrs[j] > 1 && s22[j] < -1
                val eq4 = abs(mrrs[j]) > 3
                val eq5 = drrs[j] < -1 && s22[j] > 1
                if (!(eq3 || eq4 || eq5)) continue
                val eq6 = abs(rrSec[j] / 2 - medRR[j]) < th2[j]
                val eq7 = j + 1 < rrSec.size && abs(rrSec[j] + rrSec[j + 1] - medRR[j]) < th2[j]
                when {
                    eq5 && eq7 -> { extra.add(j); i++; advanced = true; break }
                    eq3 && eq6 -> { missed.add(j); i++; advanced = true; break }
                    else -> { longShort.add(j); i++; advanced = true; break }
                }
            }
            if (!advanced) i++
        }
        return Detection(ectopic, missed, extra, longShort)
    }

    fun correct(rrMs: List<Double>, iterative: Boolean = true): Result {
        val nInput = rrMs.size
        if (nInput == 0) return Result(emptyList(), emptyList(), 0, 0)
        val labels = MutableList(nInput) { RRBeatLabel.NORMAL }
        for (i in 0 until nInput) if (rrMs[i] < RR_MIN_MS || rrMs[i] > RR_MAX_MS) labels[i] = RRBeatLabel.FLAGGED
        var working = rangeFilterPreservingIndices(rrMs)
        if (working.values.isEmpty()) return Result(emptyList(), labels, nInput, nInput)
        val initialDet = detect(working.values)
        markLabels(labels, working.indices, initialDet)
        working = applyCorrections(working, initialDet)
        var last = initialDet.allArtifactIndices.size
        if (iterative) {
            while (true) {
                val det = detect(working.values)
                val after = det.allArtifactIndices.size
                if (after >= last) break
                working = applyCorrections(working, det)
                last = after
            }
        }
        val nArtifact = labels.count { it != RRBeatLabel.NORMAL }
        return Result(working.values, labels, nInput, nArtifact)
    }

    fun rangeFilter(rr: List<Double>): List<Double> = rr.filter { it in RR_MIN_MS..RR_MAX_MS }

    private fun rangeFilterPreservingIndices(rr: List<Double>): IndexedRR {
        val idx = mutableListOf<Int>()
        val val_ = mutableListOf<Double>()
        rr.forEachIndexed { i, v -> if (v in RR_MIN_MS..RR_MAX_MS) { idx.add(i); val_.add(v) } }
        return IndexedRR(idx, val_)
    }

    private fun prepareRR(rr: MutableList<Double>): List<Double> {
        if (rr.size > 1) rr[0] = rr.drop(1).average()
        else if (rr.size == 1) rr[0] = 1.0
        return rr
    }

    private fun prepareDRR(rr: List<Double>): List<Double> {
        if (rr.isEmpty()) return emptyList()
        val d = MutableList(rr.size) { 0.0 }
        for (j in 1 until rr.size) d[j] = rr[j] - rr[j - 1]
        if (d.size > 1) d[0] = d.drop(1).average()
        return d
    }

    private fun computeThreshold(signal: List<Double>, alpha: Double, windowWidth: Int): List<Double> {
        if (signal.isEmpty()) return emptyList()
        val half = windowWidth / 2
        return List(signal.size) { i ->
            val lo = max(0, i - half)
            val hi = min(signal.size - 1, i + half)
            val slice = signal.subList(lo, hi + 1).sorted()
            val q1 = quantile(slice, 0.25)
            val q3 = quantile(slice, 0.75)
            alpha * (q3 - q1) / 2.0
        }
    }

    private fun quantile(sorted: List<Double>, q: Double): Double {
        if (sorted.isEmpty()) return 0.0
        if (sorted.size == 1) return sorted[0]
        val pos = q * (sorted.size - 1)
        val lo = kotlin.math.floor(pos).toInt()
        val hi = min(lo + 1, sorted.size - 1)
        val frac = pos - lo
        return sorted[lo] * (1 - frac) + sorted[hi] * frac
    }

    private fun rollingMedian(signal: List<Double>, order: Int): List<Double> {
        val half = order / 2
        return List(signal.size) { i ->
            val lo = max(0, i - half)
            val hi = min(signal.size - 1, i + half)
            val slice = signal.subList(lo, hi + 1).sorted()
            slice[slice.size / 2]
        }
    }

    private fun castS12(drrs: List<Double>): List<Double> {
        val pad = 2
        val padded = MutableList(drrs.size + 2 * pad) { 0.0 }
        for (i in drrs.indices) padded[pad + i] = drrs[i]
        for (i in 0 until pad) {
            padded[pad - 1 - i] = drrs[min(i, drrs.size - 1)]
            padded[pad + drrs.size + i] = drrs[max(0, drrs.size - 1 - i)]
        }
        return List(drrs.size) { idx ->
            val d = pad + idx
            when {
                padded[d] > 0 -> max(padded[d - 1], padded[d + 1])
                padded[d] < 0 -> min(padded[d - 1], padded[d + 1])
                else -> 0.0
            }
        }
    }

    private fun castS22(drrs: List<Double>): List<Double> {
        val pad = 2
        val padded = MutableList(drrs.size + 2 * pad) { 0.0 }
        for (i in drrs.indices) padded[pad + i] = drrs[i]
        for (i in 0 until pad) {
            padded[pad - 1 - i] = drrs[min(i, drrs.size - 1)]
            padded[pad + drrs.size + i] = drrs[max(0, drrs.size - 1 - i)]
        }
        return List(drrs.size) { idx ->
            val d = pad + idx
            if (padded[d] >= 0) min(padded[d + 1], padded[d + 2]) else max(padded[d + 1], padded[d + 2])
        }
    }

    private fun markLabels(labels: MutableList<RRBeatLabel>, originalIndices: List<Int>, detection: Detection) {
        fun mark(idxs: List<Int>, label: RRBeatLabel) {
            for (j in idxs) if (j < originalIndices.size) {
                val orig = originalIndices[j]
                if (orig < labels.size) labels[orig] = label
            }
        }
        mark(detection.ectopic, RRBeatLabel.ECTOPIC)
        mark(detection.missed, RRBeatLabel.MISSED)
        mark(detection.extra, RRBeatLabel.EXTRA)
        mark(detection.longShort, RRBeatLabel.LONG_SHORT)
    }

    private fun applyCorrections(series: IndexedRR, detection: Detection): IndexedRR {
        val idx = series.indices.toMutableList()
        val val_ = series.values.toMutableList()
        for (j in detection.extra.sortedDescending()) {
            if (j + 1 < val_.size) {
                val_[j] = val_[j] + val_[j + 1]
                val_.removeAt(j + 1)
                idx.removeAt(j + 1)
            }
        }
        for (j in detection.missed.sortedDescending()) {
            if (j < val_.size) {
                val half = val_[j] / 2.0
                val_[j] = half
                val_.add(j + 1, half)
                idx.add(j + 1, idx[j])
            }
        }
        val misaligned = (detection.ectopic + detection.longShort).sorted()
        for (j in misaligned) {
            when {
                j > 0 && j < val_.size - 1 -> val_[j] = (val_[j - 1] + val_[j + 1]) / 2.0
                j == 0 && val_.size > 1 -> val_[j] = val_[1]
                j == val_.size - 1 && val_.size > 1 -> val_[j] = val_[val_.size - 2]
            }
        }
        return IndexedRR(idx, val_)
    }
}
