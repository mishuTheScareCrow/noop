import Foundation
import WhoopProtocol

/// Stage A shadow runner: actigraphy sleep/wake in parallel with live `SleepStager.detectSleep`.
public enum SleepWakeActigraphyShadow {

    public static func run(day: String,
                           gravity: [GravitySample],
                           hr: [HRSample],
                           rangeStart: Int,
                           rangeEnd: Int,
                           tzOffsetSeconds: Int,
                           habitualMidsleepSec: Int? = nil,
                           liveSleepStarts: [(start: Int, end: Int)],
                           config: SleepWakeActigraphyConfig = SleepWakeActigraphyConfig()) -> SleepWakeShadowComparison {
        let shadow = SleepWakeActigraphy.detectSessions(
            gravity: gravity, hr: hr,
            rangeStart: rangeStart, rangeEnd: rangeEnd,
            tzOffsetSeconds: tzOffsetSeconds,
            habitualMidsleepSec: habitualMidsleepSec,
            config: config
        )
        var lines: [String] = []
        lines.append("[sleep-wake-a] day=\(day) liveSessions=\(liveSleepStarts.count) shadowSessions=\(shadow.sessions.count)")
        for (i, s) in shadow.sessions.enumerated() {
            lines.append(String(format: "[sleep-wake-a] shadow[%d] main=%@ nap=%@ start=%d end=%d tstMin=%.1f tibMin=%.1f eff=%.2f",
                                i, s.isMain ? "Y" : "N", s.isNap ? "Y" : "N",
                                s.start, s.end, s.metrics.tstMin, s.metrics.tibMin, s.metrics.efficiency))
        }
        for (i, live) in liveSleepStarts.enumerated() {
            lines.append("[sleep-wake-a] live[\(i)] start=\(live.start) end=\(live.end)")
        }
        let exportJSON = SleepWakeShadowExporter.json(day: day, sessions: shadow.sessions)
        return SleepWakeShadowComparison(
            day: day,
            liveSessionCount: liveSleepStarts.count,
            shadowSessionCount: shadow.sessions.count,
            shadowSessions: shadow.sessions,
            lines: lines,
            exportJSON: exportJSON
        )
    }
}
