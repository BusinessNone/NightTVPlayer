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
        VStack(spacing: 48) {
            Text("Night TV")
                .font(.title3)
                .foregroundStyle(Theme.muted)
            if let error {
                Text(error).font(.title2).foregroundStyle(Theme.text)
                Button("Get a new code") { attempt += 1 }
            } else if let code {
                Text("On your phone, go to plex.tv/link and enter")
                    .font(.title2)
                    .foregroundStyle(Theme.text)
                Text(code)
                    .font(.system(size: 160, weight: .semibold, design: .monospaced))
                    .kerning(24)
                    .foregroundStyle(Theme.accent)
                ProgressView().tint(Theme.muted)
            } else {
                ProgressView().tint(Theme.muted)
            }
        }
        .task(id: attempt) { await signIn() }
    }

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
