import AVFoundation
import SwiftUI
import UIKit

/// Full-screen video with the dim overlay. Swipe up/down changes dimming, Play/Pause toggles,
/// Menu returns to the Picker. No AVPlayerViewController transport bar (it is bright).
struct PlayerView: View {
    @Environment(AppModel.self) private var model
    let showKey: String?

    @State private var controller: PlayerController?
    @State private var showsDimLevel = false
    @State private var dimHideTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Color.black

            if let controller {
                VideoSurface(player: controller.player)

                // FR-23: drawn under the dim overlay so it dims with the picture.
                if controller.showsNowPlaying, let info = controller.nowPlaying {
                    NowPlayingLabel(info: info)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(80)
                        .transition(.opacity)
                }
            }

            // FR-20: black overlay, 0 to 80%.
            Color.black.opacity(model.dimOpacity)

            if let controller {
                StatusOverlay(status: controller.status)
            }

            if showsDimLevel {
                DimIndicator(step: model.dimStep)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(60)
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.4), value: controller?.showsNowPlaying)
        .animation(.easeInOut(duration: 0.3), value: showsDimLevel)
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
        .onAppear {
            focused = true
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
        }
    }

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
                    .frame(width: 14, height: 30)
            }
        }
        .padding(16)
        .background(Color.black.opacity(0.6), in: Capsule())
    }
}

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
                message("That's every episode for tonight. Press Menu to go back.")
            case .failed(let text):
                message("\(text) Press Menu to go back.")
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
            .padding(80)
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
