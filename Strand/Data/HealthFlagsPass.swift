import Foundation
import StrandAnalytics
import WhoopStore
import WhoopProtocol

/// UserDefaults keys for baseline-deviation health flags (mirrored on Android `NoopPrefs`).
enum HealthFlagsPrefsStore {
    static let anomaly = "healthFlags.anomaly"
    static let cycle = "healthFlags.cycle"
    static let irregularPulse = "healthFlags.irregularPulse"
    static let breathingPattern = "healthFlags.breathingPattern"
    static let daytimeStress = "healthFlags.daytimeStress"
    static let legacyIllness = "behavior.illnessWatch"
    static let legacyCycle = "noopCycleAwareness"

    static func load() -> HealthFlagsPrefs {
        let d = UserDefaults.standard
        migrateIfNeeded(d)
        return HealthFlagsPrefs(
            anomaly: d.bool(forKey: anomaly),
            cycle: d.bool(forKey: cycle),
            irregularPulse: d.bool(forKey: irregularPulse),
            breathingPattern: d.bool(forKey: breathingPattern),
            daytimeStress: d.bool(forKey: daytimeStress))
    }

    static func save(_ prefs: HealthFlagsPrefs) {
        let d = UserDefaults.standard
        d.set(prefs.anomaly, forKey: anomaly)
        d.set(prefs.cycle, forKey: cycle)
        d.set(prefs.irregularPulse, forKey: irregularPulse)
        d.set(prefs.breathingPattern, forKey: breathingPattern)
        d.set(prefs.daytimeStress, forKey: daytimeStress)
        d.set(prefs.anomaly, forKey: legacyIllness)
        d.set(prefs.cycle, forKey: legacyCycle)
    }

    private static func migrateIfNeeded(_ d: UserDefaults) {
        if d.object(forKey: anomaly) == nil, d.object(forKey: legacyIllness) != nil {
            d.set(d.bool(forKey: legacyIllness), forKey: anomaly)
        }
        if d.object(forKey: cycle) == nil, d.object(forKey: legacyCycle) != nil {
            d.set(d.bool(forKey: legacyCycle), forKey: cycle)
        }
    }

    static var anyEnabled: Bool {
        let p = load()
        return p.anomaly || p.cycle || p.irregularPulse || p.breathingPattern || p.daytimeStress
    }
}

/// Orchestrates health-flag computation + persistence after daily metrics are scored.
enum HealthFlagsPass {

    static func recomputeRecent(store: WhoopStore,
                                deviceId: String,
                                days: [DailyMetric],
                                ownerForDay: (String) -> String) async {
        guard HealthFlagsPrefsStore.anyEnabled else { return }
        let prefs = HealthFlagsPrefsStore.load()
        let sorted = days.sorted { $0.day < $1.day }
        guard sorted.count >= 2 else { return }
        for (idx, day) in sorted.enumerated() {
            let historyDays = Array(sorted.prefix(idx))
            let priorCusum = (try? await store.priorAnomalyCusum(deviceId: deviceId, beforeDay: day.day)) ?? 0
            let owner = ownerForDay(day.day)
            let input = await buildInput(
                target: day,
                history: historyDays,
                allSorted: sorted,
                store: store,
                ownerDeviceId: owner,
                priorCusum: priorCusum,
                context: .init(baselineTrusted: historyDays.count >= 14))
            let result = HealthFlagsComputer.compute(input, prefs: prefs)
            let anomaly = AnomalyDetectorEngine.evaluate(
                today: input.anomalyToday,
                history: input.anomalyHistory,
                priorCusum: priorCusum,
                context: input.anomalyContext)
            let cycle = prefs.cycle
                ? CycleCoverlineEngine.evaluate(nights: input.cycleTemps)
                : nil
            try? await HealthFlagIndexer.persist(
                result: result,
                anomalyCusum: anomaly.cusumValue,
                cycle: cycle,
                store: store,
                deviceId: deviceId)
        }
    }

    private static func buildInput(target: DailyMetric,
                                   history: [DailyMetric],
                                   allSorted: [DailyMetric],
                                   store: WhoopStore,
                                   ownerDeviceId: String,
                                   priorCusum: Double,
                                   context: IllnessSignalEngine.Context) async -> HealthFlagsComputer.DayInputs {
        let todayZ = nightZ(for: target, base: history)
        let histZ = history.suffix(AnomalyDetectorEngine.historyWindow).map { h in
            let base = history.filter { $0.day < h.day }
            return nightZ(for: h, base: base)
        }
        let cycleTemps = allSorted.map { CycleCoverlineEngine.NightTemp(day: $0.day, tempC: $0.skinTempDevC) }

        let (from, to) = dayBounds(target.day)
        let rr = (try? await store.rrIntervals(deviceId: ownerDeviceId, from: from, to: to, limit: 200_000)) ?? []
        let qRows = (try? await store.signalQualityWindows(deviceId: ownerDeviceId, from: from, to: to)) ?? []
        let windows = qRows.map { w in
            SignalQualityWindow(
                windowStartTs: w.windowStartTs,
                epochSec: w.epochSec,
                quality: w.quality,
                artifactRatio: w.artifactRatio,
                coverage: w.coverage,
                motionState: MotionState(rawValue: w.motionState) ?? .unknown,
                nRrInput: w.nRrInput,
                nRrArtifact: w.nRrArtifact,
                algoVersion: w.algoVersion)
        }
        let pulseToday = IrregularPulseScreening.scoreStillWindows(rr: rr, qualityWindows: windows)
        var trailingPulse: [Double] = []
        var trailingSI: [Double] = []
        for h in history.suffix(14) {
            let b = dayBounds(h.day)
            let rrH = (try? await store.rrIntervals(deviceId: ownerDeviceId, from: b.0, to: b.1, limit: 50_000)) ?? []
            let qH = (try? await store.signalQualityWindows(deviceId: ownerDeviceId, from: b.0, to: b.1)) ?? []
            let wH = qH.map { r in
                SignalQualityWindow(windowStartTs: r.windowStartTs, epochSec: r.epochSec, quality: r.quality,
                                    artifactRatio: r.artifactRatio, coverage: r.coverage,
                                    motionState: MotionState(rawValue: r.motionState) ?? .unknown,
                                    nRrInput: r.nRrInput, nRrArtifact: r.nRrArtifact, algoVersion: r.algoVersion)
            }
            if let s = IrregularPulseScreening.scoreStillWindows(rr: rrH, qualityWindows: wH) {
                trailingPulse.append(s.score)
            }
            if let si = DaytimeStressFlag.scoreDay(rr: rrH, qualityWindows: wH) {
                trailingSI.append(si.stressIndex)
            }
        }
        let stressToday = DaytimeStressFlag.scoreDay(rr: rr, qualityWindows: windows)

        let resp = (try? await store.respSamples(deviceId: ownerDeviceId, from: from, to: to, limit: 50_000)) ?? []
        var respIntervals: [Double] = []
        if resp.count >= 2 {
            for i in 1..<resp.count {
                let dt = Double(resp[i].ts - resp[i - 1].ts)
                if dt > 0 { respIntervals.append(dt) }
            }
        }
        let motionFrac = await sleepMotionFraction(store: store, deviceId: ownerDeviceId, day: target.day, from: from, to: to)
        let sleepBreathing = SleepBreathingPatternFlag.NightInput(
            respIntervalsSec: respIntervals,
            motionFraction: motionFrac,
            quality: target.respRateBpm != nil ? 0.7 : 0.3)

        return HealthFlagsComputer.DayInputs(
            day: target.day,
            anomalyToday: todayZ,
            anomalyHistory: histZ,
            priorAnomalyCusum: priorCusum,
            anomalyContext: context,
            cycleTemps: cycleTemps,
            pulseToday: pulseToday,
            pulseTrailingScores: trailingPulse,
            sleepBreathing: sleepBreathing,
            stressToday: stressToday,
            stressTrailingSI: trailingSI)
    }

    private static func nightZ(for day: DailyMetric, base: [DailyMetric]) -> AnomalyDetectorEngine.NightZ {
        func zIllness(_ kp: (DailyMetric) -> Double?, cfgKey: String, illnessUp: Bool) -> Double? {
            guard let cfg = Baselines.metricCfg[cfgKey], let v = kp(day) else { return nil }
            let state = Baselines.foldHistory(base.map(kp), cfg: cfg)
            guard state.usable else { return nil }
            let dev = Baselines.deviation(v, state: state)
            return illnessUp ? dev.z : -dev.z
        }
        let skin: Double? = day.skinTempDevC.map { $0 / 0.3 }
        return AnomalyDetectorEngine.NightZ(
            restingHR: zIllness({ $0.restingHr.map(Double.init) }, cfgKey: "resting_hr", illnessUp: true),
            rmssd: zIllness({ $0.avgHrv }, cfgKey: "hrv", illnessUp: false),
            skinTemp: skin,
            respiration: zIllness({ $0.respRateBpm }, cfgKey: "resp", illnessUp: true))
    }

    private static func dayBounds(_ day: String) -> (Int, Int) {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        fmt.timeZone = .current
        guard let d = fmt.date(from: day) else { return (0, 0) }
        let start = Int(d.timeIntervalSince1970)
        return (start, start + 86_400)
    }

    private static func sleepMotionFraction(store: WhoopStore, deviceId: String,
                                            day: String, from: Int, to: Int) async -> Double {
        let sessions = (try? await store.sleepSessions(deviceId: deviceId, from: from, to: to, limit: 5)) ?? []
        guard let s = sessions.first else { return 0 }
        guard let motion = try? await store.sessionMotion(deviceId: deviceId, sessionStart: s.startTs),
              !motion.isEmpty else { return 0 }
        let moving = motion.filter { $0 > 0.15 }.count
        return Double(moving) / Double(motion.count)
    }
}
