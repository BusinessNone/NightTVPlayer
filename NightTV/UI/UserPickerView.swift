import SwiftUI
import NightTVKit

/// FR-2: lists Plex Home users. "Night TV" gets focus first; protected users ask for a PIN.
struct UserPickerView: View {
    @Environment(AppModel.self) private var model
    @State private var users: [PlexHomeUser] = []
    @State private var loading = true
    @State private var error: String?
    @State private var pinUser: PlexHomeUser?
    @State private var pin = ""
    @State private var working = false
    @FocusState private var focused: String?

    var body: some View {
        VStack(spacing: 48) {
            Text("Who is watching at night?")
                .font(.title2)
                .foregroundStyle(Theme.text)
            Text("Pick the Plex user that should record what plays. Use a separate \"Night TV\" user to keep your own history clean.")
                .font(.callout)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 1100)

            if loading || working {
                ProgressView().tint(Theme.muted)
            } else if let pinUser {
                pinEntry(for: pinUser)
            } else {
                userList
            }

            if let error {
                Text(error).foregroundStyle(Theme.accent)
            }

            Button("Sign out") { model.signOut() }
                .padding(.top, 24)
        }
        .padding(80)
        .task { await loadUsers() }
        .onExitCommand {
            if pinUser != nil { pinUser = nil; pin = ""; error = nil }
        }
    }

    private var userList: some View {
        HStack(spacing: 48) {
            ForEach(users) { user in
                Button {
                    choose(user)
                } label: {
                    VStack(spacing: 16) {
                        Image(systemName: user.title == "Night TV" ? "moon.stars.fill" : "person.crop.circle")
                            .font(.system(size: 80))
                            .foregroundStyle(Theme.accent)
                        Text(user.title).foregroundStyle(Theme.text)
                        if user.isProtected {
                            Image(systemName: "lock.fill").font(.caption).foregroundStyle(Theme.muted)
                        }
                    }
                    .frame(width: 260, height: 260)
                }
                .buttonStyle(.card)
                .focused($focused, equals: user.uuid)
            }
        }
        .defaultFocus($focused, users.first { $0.title == "Night TV" }?.uuid ?? users.first?.uuid)
    }

    private func pinEntry(for user: PlexHomeUser) -> some View {
        VStack(spacing: 32) {
            Text("PIN for \(user.title)").foregroundStyle(Theme.text)
            SecureField("PIN", text: $pin)
                .keyboardType(.numberPad)
                .frame(width: 400)
                .onSubmit { submit(user, pin: pin) }
            HStack(spacing: 40) {
                Button("Continue") { submit(user, pin: pin) }
                    .disabled(pin.isEmpty)
                Button("Cancel") { pinUser = nil; pin = ""; error = nil }
            }
        }
    }

    private func loadUsers() async {
        guard let account = model.tokens.token(.account) else {
            model.signOut()
            return
        }
        loading = true
        defer { loading = false }
        do {
            users = try await model.auth.homeUsers(accountToken: account)
            if users.isEmpty { error = "No Plex Home users found. Create a \"Night TV\" managed user in Plex." }
        } catch PlexError.unauthorized {
            model.signOut()
        } catch {
            self.error = AppModel.message(for: error)
        }
    }

    private func choose(_ user: PlexHomeUser) {
        error = nil
        if user.isProtected {
            pin = ""
            pinUser = user
        } else {
            submit(user, pin: nil)
        }
    }

    private func submit(_ user: PlexHomeUser, pin: String?) {
        working = true
        Task {
            defer { working = false }
            do {
                try await model.selectUser(user, pin: pin)
            } catch PlexError.userSwitchRequiresPIN {
                pinUser = user
            } catch {
                self.error = AppModel.message(for: error)
            }
            self.pin = ""
        }
    }
}
