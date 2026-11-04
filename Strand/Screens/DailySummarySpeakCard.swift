import SwiftUI
import AVFoundation
import StrandAnalytics
import StrandDesign
import WhoopStore
#if os(macOS)
import AppKit
#endif

/// "Listen to summary" on Today — offline TTS of [DailySummaryEngine] output.
struct DailySummarySpeakCard: View {
    @EnvironmentObject var repo: Repository
    @State private var speaking = false

    private let synth = AVSpeechSynthesizer()

    var body: some View {
        let today = Repository.localDayKey(Date())
        let day = repo.days.last(where: { $0.day == today })
        let input = DailySummaryEngine.Input(
            charge: day?.recovery,
            effort: day?.strain,
            restScore: nil,
            sleepHours: day?.totalSleepMin.map { $0 / 60.0 })
        let out = DailySummaryEngine.summarize(input)

        if out.quality >= 0.34 {
            NoopCard(tint: StrandPalette.accent) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Daily summary").strandOverline()
                        Text(out.paragraph)
                            .font(StrandFont.footnote)
                            .foregroundStyle(StrandPalette.textTertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    NoopButton(speaking ? "Stop" : "Listen", systemImage: "speaker.wave.2", kind: .secondary) {
                        if speaking {
                            synth.stopSpeaking(at: .immediate)
                            speaking = false
                        } else {
                            let u = AVSpeechUtterance(string: out.paragraph)
                            u.rate = AVSpeechUtteranceDefaultSpeechRate
                            synth.speak(u)
                            speaking = true
                        }
                    }
                    .fixedSize()
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Daily summary. \(out.paragraph)")
        }
    }
}

enum TrendSonificationPrefs {
    static let key = "noop.trendSonification"
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

#if os(macOS)
enum TrendSonificationEngine {
    /// Optional sonification hook — off by default ([TrendSonificationPrefs]).
    static func playNormalizedSeries(_ values: [Double]) {
        guard TrendSonificationPrefs.enabled, values.count >= 2 else { return }
        NSSound.beep()
    }
}
#endif
