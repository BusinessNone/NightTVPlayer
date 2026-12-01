import AVFoundation
import SwiftUI
import UIKit

/// Full-screen video with the dim overlay. No AVPlayerViewController transport bar (it is bright).
/// tvOS: swipe up/down changes dimming, Play/Pause toggles, Menu returns to the Picker.
/// iOS: drag up/down changes dimming; a tap shows dim back and play/pause buttons for a few seconds.
/// The screen stays on while playing; locking the phone stops playback (see AppModel.didEnterBackground).
struct PlayerView: View {
    @Environment(AppModel.self) private var model
    let showKey: String?

    @State private var controller: PlayerController?
    @State private var showsDimLevel = false
    @State private var dimHideTask: Task<Void, Never>?
    @FocusState private var focused: Bool
#if os(iOS)
    @State private var showsControls = false
    @State private var controlsHideTask: Task<Void, Never>?
    @State private var dragStepsApplied = 0
#endif

    var body: some View {
        ZStack {
            Color.black

            if let controller {
                VideoSurface(player: controller.player)

                // FR-23: drawn under the dim overlay so it dims with the picture.
                if controller.showsNowPlaying, let info = controller.nowPlaying {
                    NowPlayingLabel(info: info)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(Metrics.screenPadding)
                        .transition(.opacity)
                }
            }

            // FR-20: black overlay, 0 to 80%.
            Color.black.opacity(model.dimOpacity)

            if let controller, !controlsCoverStatus {
                StatusOverlay(status: controller.status)
            }

            if showsDimLevel {
                DimIndicator(step: model.dimStep)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(Metrics.screenPadding * 0.75)
                    .transition(.opacity)
            }

#if os(iOS)
            if showsControls, let controller {
                TouchControls(
                    isPaused: controller.status == .paused,
                    back: { model.returnToPicker() },
                    togglePlayPause: { controller.togglePlayPause(); revealControls() }
                )
                .transition(.opacity)
            }
#endif
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.4), value: controller?.showsNowPlaying)
        .animation(.easeInOut(duration: 0.3), value: showsDimLevel)
#if os(tvOS)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onMoveCommand { direction in
            switch direction {
            case .up: changeDim(by: -1)
            case .down: changeDim(by: 1)
            default: break
            }
        }
        .onPlayPauseCommand { controller?.togglePlayPause() }
        .onExitCommand { model.returnToPicker() }
#else
        .animation(.easeInOut(duration: 0.3), value: showsControls)
        .contentShape(Rectangle())
        .onTapGesture { showsControls ? hideControls() : revealControls() }
        .gesture(dimDrag)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
#endif
        .onAppear {
            focused = true
#if os(iOS)
            // Play sound even with the silent switch on. No background audio mode is declared,
            // so locking the phone still suspends the app and playback stops.
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try? AVAudioSession.sharedInstance().setActive(true)
#endif
            // FR-17: no screensaver or sleep while playing.
            UIApplication.shared.isIdleTimerDisabled = true
            if controller == nil, let made = model.makePlayer(showKey: showKey) {
                controller = made
                made.start()
            }
        }
        .onDisappear {
            controller?.stop()
            dimHideTask?.cancel()
            UIApplication.shared.isIdleTimerDisabled = false
#if os(iOS)
            controlsHideTask?.cancel()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
#endif
        }
    }

    /// On iOS the tap controls show their own play/pause button in the same spot.
    private var controlsCoverStatus: Bool {
#if os(iOS)
        showsControls && controller?.status == .paused
#else
        false
#endif
    }

#if os(iOS)
    /// Every 40 points of vertical drag is one dim step: up is brighter, down is darker.
    private var dimDrag: some Gesture {
        DragGesture(minimumDistance: 20)
            .onChanged { value in
                let steps = Int(value.translation.height / 40)
                if steps != dragStepsApplied {
                    changeDim(by: steps - dragStepsApplied)
                    dragStepsApplied = steps
                }
            }
            .onEnded { _ in dragStepsApplied = 0 }
    }

    private func revealControls() {
        showsControls = true
        controlsHideTask?.cancel()
        controlsHideTask = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { showsControls = false }
        }
    }

    private func hideControls() {
        controlsHideTask?.cancel()
        showsControls = false
    }
#endif

    /// FR-21: swipe up = brighter, swipe down = darker; the level shows for 2 s.
    private func changeDim(by delta: Int) {
        model.adjustDim(by: delta)
        showsDimLevel = true
        dimHideTask?.cancel()
        dimHideTask = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { showsDimLevel = false }
        }
    }
}

private struct NowPlayingLabel: View {
    let info: PlayerController.NowPlaying

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(info.show).font(.headline)
            Text([info.code, info.title].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                .font(.callout)
        }
        .foregroundStyle(Color(white: 0.8))
        .shadow(color: .black, radius: 8)
    }
}

private struct DimIndicator: View {
    let step: Int

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "moon.fill").foregroundStyle(Theme.muted)
            ForEach(0..<8, id: \.self) { i in
                Capsule()
                    .fill(i < step ? Theme.muted : Color(white: 0.15))
                    .frame(width: Self.barWidth, height: Self.barHeight)
            }
        }
        .padding(16)
        .background(Color.black.opacity(0.6), in: Capsule())
    }

#if os(tvOS)
    private static let barWidth: CGFloat = 14
    private static let barHeight: CGFloat = 30
#else
    private static let barWidth: CGFloat = 8
    private static let barHeight: CGFloat = 18
#endif
}

#if os(iOS)
/// Dim back and play/pause buttons shown briefly after a tap. Never bright.
private struct TouchControls: View {
    let isPaused: Bool
    let back: () -> Void
    let togglePlayPause: () -> Void

    var body: some View {
        ZStack {
            Button(action: back) {
                Image(systemName: "chevron.backward")
                    .font(.title2)
                    .frame(width: 56, height: 56)
            }
            .accessibilityLabel("Back")
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(20)

            Button(action: togglePlayPause) {
                Image(systemName: isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 36))
                    .frame(width: 88, height: 88)
                    .background(Color.black.opacity(0.6), in: Circle())
            }
            .accessibilityLabel(isPaused ? "Play" : "Pause")
        }
        .foregroundStyle(Color(white: 0.4))
        .buttonStyle(.plain)
    }
}
#endif

/// Dim status text over the video. Never a bright surface, errors included.
private struct StatusOverlay: View {
    let status: PlayerController.Status

    var body: some View {
        Group {
            switch status {
            case .loading:
                ProgressView().tint(Color(white: 0.35))
            case .paused:
                Image(systemName: "pause.fill").font(.system(size: 60)).foregroundStyle(Color(white: 0.35))
            case .reconnecting:
                message("Reconnecting to Plex…")
            case .finished:
                message("That's every episode for tonight. \(Metrics.backHint)")
            case .failed(let text):
                message("\(text) \(Metrics.backHint)")
            case .playing:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.title3)
            .foregroundStyle(Color(white: 0.4))
            .multilineTextAlignment(.center)
            .padding(Metrics.screenPadding)
    }
}

/// AVPlayerLayer host.
private struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.backgroundColor = .black
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: PlayerLayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
    }
}

private final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    // layerClass guarantees the layer type.
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
