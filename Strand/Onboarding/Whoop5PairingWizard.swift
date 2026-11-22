import SwiftUI
import StrandDesign

/// Guided WHOOP 5.0 / MG bond. Fail states name the other phone, not a raw strap log.
struct Whoop5PairingWizard: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    var onFinished: () -> Void

    private enum Step: Int, CaseIterable {
        case quitWhoop, pairingMode, connect, hello, r22
    }
    @State private var step: Step = .quitWhoop
    @State private var r22Sent = false

    var body: some View {
        ScreenScaffold(title: "Pair WHOOP 5.0",
                       subtitle: "One encrypted bond. This phone is the strap’s home.") {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                stepDots
                NoopCard {
                    VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                        Text(title).font(StrandFont.title2)
                        Text(bodyCopy)
                            .font(StrandFont.body)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let hint = live.pairingHint {
                            Text(friendlyHint(hint))
                                .font(StrandFont.subhead)
                                .foregroundStyle(StrandPalette.metricRose)
                        }
                        if live.encryptedBond {
                            Text("Link established — CLIENT_HELLO acked.")
                                .font(StrandFont.subhead)
                                .foregroundStyle(StrandPalette.chargeColor)
                        }
                    }
                }
                HStack {
                    if step != .quitWhoop {
                        NoopButton("Back", systemImage: "chevron.left", kind: .secondary) {
                            if let prev = Step(rawValue: step.rawValue - 1) { step = prev }
                        }
                    }
                    if step == .r22 {
                        NoopButton("Skip", kind: .tertiary, action: onFinished)
                    }
                    Spacer()
                    NoopButton(primaryTitle, systemImage: "arrow.right", kind: .primary, action: advance)
                }
            }
        }
    }

    private var stepDots: some View {
        HStack(spacing: 6) {
            ForEach(Step.allCases, id: \.rawValue) { s in
                Circle()
                    .fill(s.rawValue <= step.rawValue ? StrandPalette.accent : StrandPalette.hairline)
                    .frame(width: 8, height: 8)
            }
        }
    }

    private var title: String {
        switch step {
        case .quitWhoop: return "Quit the WHOOP app"
        case .pairingMode: return "Put the band in pairing mode"
        case .connect: return "Scan from this iPhone"
        case .hello: return "Wait for the encrypted bond"
        case .r22: return "Unlock overnight streams (optional)"
        }
    }

    private var bodyCopy: String {
        switch step {
        case .quitWhoop:
            return "The strap holds one encrypted Bluetooth bond. Fully quit the official WHOOP app (swipe it away) and leave it off. Live heart rate can still leak to more than one app; history, buzz, and sleep cannot."
        case .pairingMode:
            return "Tap the sensor firmly until the LEDs flash blue. If this phone already lists the strap under Settings → Bluetooth, Forget This Device first."
        case .connect:
            return "This wizard will scan as WHOOP 5.0 / MG. Stay on this screen until the bond completes. If pairing is refused, the strap is still bonded to another phone — go back to step 1."
        case .hello:
            return live.encryptedBond
                ? "The encrypted channel is up. History offload and haptics can run from this phone."
                : "Waiting for CLIENT_HELLO. If you only see live heart rate, you are not fully paired yet."
        case .r22:
            return "Optional: send the same feature-flag sequence the official app uses so deeper overnight packets can flow. Experimental, reversible, iPhone only. MG ECG and blood pressure are not offered."
        }
    }

    private var primaryTitle: LocalizedStringKey {
        switch step {
        case .quitWhoop, .pairingMode: return "Next"
        case .connect: return live.connected ? "Continue" : "Scan & Connect"
        case .hello: return live.encryptedBond ? "Continue" : "Waiting…"
        case .r22: return r22Sent ? "Done" : "Send enable sequence"
        }
    }

    private func advance() {
        switch step {
        case .quitWhoop:
            step = .pairingMode
        case .pairingMode:
            step = .connect
        case .connect:
            let targetModel: WhoopModel = WhoopModel.persisted == .whoop5mg ? .whoop5mg : .whoop5
            UserDefaults.standard.set(targetModel.rawValue, forKey: "selectedWhoopModel")
            model.scan(model: targetModel)
            if live.connected || live.encryptedBond { step = .hello }
        case .hello:
            guard live.encryptedBond else { return }
            step = .r22
        case .r22:
            if !r22Sent && live.encryptedBond {
                UserDefaults.standard.set(true, forKey: PuffinExperiment.deepDataKey)
                model.ble.enableWhoop5DeepData()
                r22Sent = true
                return
            }
            onFinished()
        }
    }

    private func friendlyHint(_ raw: String) -> String {
        if raw.localizedCaseInsensitiveContains("insufficient")
            || raw.localizedCaseInsensitiveContains("refusing to pair")
            || raw.localizedCaseInsensitiveContains("WHOOP app") {
            return "Still bonded to another phone or the official WHOOP app. Fully quit that app, forget the strap in Bluetooth settings, then tap the band until the LEDs flash blue."
        }
        return raw
    }
}
