import SwiftUI
import AuthenticationServices
import StrandDesign
import StrandSync
import WhoopStore

/// Sign in with Apple + Neon sync status. API URL is user-configured; Neon credentials stay on the server.
struct CloudSyncView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(CloudSyncSettings.baseURLKey) private var urlText = ""
    @AppStorage(CloudSyncSettings.enabledKey) private var enabled = false
    @State private var status = ""
    @State private var busy = false

    var body: some View {
        ScreenScaffold(title: "Cloud Sync",
                       subtitle: "iPhone owns the strap. Mac is the dashboard. Neon holds the replica.") {
            VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
                NoopCard {
                    VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                        SectionHeader("API", overline: "Your server")
                        TextField("https://sync.example.com", text: $urlText)
                            .textFieldStyle(.roundedBorder)
                            .onChangeCompat(of: urlText) { _ in
                                CloudSyncSettings.baseURL = URL(string: urlText.trimmingCharacters(in: .whitespaces))
                            }
                        Toggle("Enable cloud sync", isOn: $enabled)
                            .onChangeCompat(of: enabled) { on in
                                CloudSyncSettings.isEnabled = on
                                if on { Task { await runSync() } }
                            }
                        Text("The app never talks to Neon directly. Paste the HTTPS origin of the sync API in server/.")
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textTertiary)
                    }
                }
                NoopCard {
                    VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                        SectionHeader("Account", overline: "Sign in with Apple")
                        if CloudSyncSettings.token() != nil {
                            Text("Signed in\(CloudSyncSettings.appleUserID.map { " · \($0.prefix(8))…" } ?? "").")
                                .font(StrandFont.subhead)
                            NoopButton("Sign out", systemImage: "rectangle.portrait.and.arrow.right", kind: .secondary) {
                                CloudSyncSettings.clearSession()
                                enabled = false
                                status = "Signed out."
                            }
                        } else {
                            SignInWithAppleButton(.signIn) { request in
                                request.requestedScopes = [.email]
                            } onCompletion: { result in
                                Task { await handleApple(result) }
                            }
                            .signInWithAppleButtonStyle(.white)
                            .frame(height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                NoopCard {
                    VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                        SectionHeader("Status", overline: "Replica")
                        if let at = CloudSyncSettings.lastSuccessAt {
                            Text("Last sync \(at.formatted(date: .abbreviated, time: .shortened))")
                                .font(StrandFont.subhead)
                        }
                        if let err = CloudSyncSettings.lastError {
                            Text(err).font(StrandFont.caption).foregroundStyle(StrandPalette.metricRose)
                        }
                        if !status.isEmpty {
                            Text(status).font(StrandFont.subhead)
                        }
                        NoopButton(busy ? "Syncing…" : "Sync now", systemImage: "arrow.triangle.2.circlepath",
                                   kind: .primary) {
                            Task { await runSync() }
                        }
                        .disabled(busy || !enabled)
                    }
                }
            }
        }
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let err):
            status = err.localizedDescription
        case .success(let auth):
            guard let cred = auth.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = cred.identityToken,
                  let token = String(data: tokenData, encoding: .utf8) else {
                status = "Apple did not return an identity token."
                return
            }
            CloudSyncSettings.baseURL = URL(string: urlText.trimmingCharacters(in: .whitespaces))
            do {
                let client = CloudSyncClient()
                let resp = try await client.exchangeAppleIdentityToken(token)
                CloudSyncSettings.saveToken(resp.token)
                CloudSyncSettings.appleUserID = cred.user
                status = "Signed in."
                if enabled { await runSync() }
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private func runSync() async {
        busy = true
        defer { busy = false }
        guard let store = await model.repo.storeHandle() else {
            status = "Local store is not open yet."
            return
        }
        status = await model.cloudSync.sync(store: store, deviceId: model.deviceId)
    }
}
