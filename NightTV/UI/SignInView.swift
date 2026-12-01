import SwiftUI
import NightTVKit

/// FR-1: shows a 4-character code for plex.tv/link and waits for the account token.
/// Back exits the app (no exit handler here).
struct SignInView: View {
    @Environment(AppModel.self) private var model
    @State private var code: String?
    @State private var error: String?
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: Metrics.sectionSpacing) {
            Text("Night TV")
                .font(.title3)
                .foregroundStyle(Theme.muted)
            if let error {
                Text(error).font(.title2).foregroundStyle(Theme.text)
                Button("Get a new code") { attempt += 1 }
            } else if let code {
                Text(Self.instruction)
                    .font(.title2)
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                Text(code)
                    .font(.system(size: Metrics.signInCode, weight: .semibold, design: .monospaced))
                    .kerning(Metrics.signInKerning)
                    .foregroundStyle(Theme.accent)
#if os(iOS)
                HStack(spacing: 24) {
                    Button("Copy code") { UIPasteboard.general.string = code }
                    Link("Open plex.tv/link", destination: Self.linkURL)
                }
                .tint(Theme.accent)
#endif
                ProgressView().tint(Theme.muted)
            } else {
                ProgressView().tint(Theme.muted)
            }
        }
        .padding(Metrics.screenPadding)
        .task(id: attempt) { await signIn() }
    }

#if os(tvOS)
    private static let instruction = "On your phone, go to plex.tv/link and enter"
#else
    private static let instruction = "Go to plex.tv/link and enter"
    private static let linkURL = URL(string: "https://plex.tv/link")!
#endif

    private func signIn() async {
        code = nil
        error = nil
        do {
            let pin = try await model.auth.createPIN()
            code = pin.code
            let token = try await model.auth.waitForAccountToken(pinID: pin.id)
            model.didSignIn(accountToken: token)
        } catch is CancellationError {
            return
        } catch {
            self.error = AppModel.message(for: error)
        }
    }
}
