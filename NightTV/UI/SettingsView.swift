import SwiftUI
import NightTVKit

/// Plex user, server URL, and the "Sleep shows" list (FR-4, FR-6 to FR-9). Menu returns to the Picker.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var serverText = ""
    @State private var serverMessage: String?
    @State private var savingServer = false

    var body: some View {
#if os(tvOS)
        list
            .padding(.horizontal, 80)
#else
        NavigationStack {
            list
                .navigationTitle("Settings")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { model.returnToPicker() }
                    }
                }
        }
#endif
    }

    private var list: some View {
        List {
            Section {
                LabeledContent("Plex user", value: model.homeUserTitle ?? "Not selected")
                TextField("Server URL (blank = automatic, e.g. \(SettingsStore.defaultServerURL))", text: $serverText)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit { saveServer() }
                if savingServer {
                    ProgressView().tint(Theme.muted)
                } else if let serverMessage {
                    Text(serverMessage).foregroundStyle(Theme.muted)
                }
                Button("Switch user") { model.switchUser() }
                Button("Sign out") { model.signOut() }
            } header: {
                Text("Plex")
            }

            Section {
                if model.showsLoading {
                    ProgressView().tint(Theme.muted)
                } else if model.shows.isEmpty {
                    Text(model.showsError ?? "No TV shows found on the server.").foregroundStyle(Theme.muted)
                    if model.library != nil {
                        Button("Reload") { Task { await model.loadShows() } }
                    }
                }
                ForEach(model.shows) { show in
                    Button {
                        model.toggleStar(show.ratingKey)
                    } label: {
                        ShowRow(show: show, starred: model.isStarred(show.ratingKey),
                                posterURL: show.thumb.flatMap { model.library?.posterURL(thumb: $0) })
                    }
                }
            } header: {
                Text("Sleep shows · \(model.starredKeys.count) starred")
            }
        }
        .onAppear { serverText = model.serverURLText }
        .onMenuButton { model.returnToPicker() }
    }

    private func saveServer() {
        savingServer = true
        serverMessage = nil
        Task {
            let saved = await model.setServerOverride(serverText)
            savingServer = false
            serverText = model.serverURLText
            if !saved {
                serverMessage = "Use https, or http on your home network (for example \(SettingsStore.defaultServerURL))."
            } else if case .connectionFailed(let message) = model.phase {
                serverMessage = message
            } else {
                serverMessage = serverText.isEmpty ? "Finding the server automatically." : "Connected."
            }
        }
    }
}

private struct ShowRow: View {
    let show: PlexShow
    let starred: Bool
    let posterURL: URL?

    var body: some View {
        HStack(spacing: Metrics.rowSpacing) {
            PosterView(url: posterURL)
                .frame(width: 60, height: 90)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            Text(show.title).foregroundStyle(Theme.text).lineLimit(2)
            Spacer()
            if let count = show.leafCount {
                Text("\(count) episodes").foregroundStyle(Theme.muted)
            }
            Image(systemName: starred ? "star.fill" : "star")
                .foregroundStyle(starred ? Theme.accent : Theme.muted)
        }
    }
}
