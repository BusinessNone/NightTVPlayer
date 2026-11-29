import SwiftUI

@main
struct NightTVApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
        }
    }
}

/// Routes between sign-in, user selection, and the main screens.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            content
        }
        .task { await model.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.didEnterBackground() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .launching, .connecting:
            StatusView(title: "Connecting to Plex", showsSpinner: true)
        case .signIn:
            SignInView()
        case .chooseUser:
            UserPickerView()
        case .connectionFailed(let message):
            if model.screen == .settings {
                SettingsView()
            } else {
                StatusView(title: message, detail: "Check that the Plex server is on.") {
                    Button("Retry") { Task { await model.connect() } }
                    Button("Settings") { model.screen = .settings }
                }
            }
        case .ready:
            switch model.screen {
            case .picker: PickerView()
            case .settings: SettingsView()
            case .player(let showKey): PlayerView(showKey: showKey)
            }
        }
    }
}
