import SwiftUI
import UIKit

/// Dark bedroom palette: near-black surfaces and muted text. Nothing bright.
enum Theme {
    static let background = Color(red: 0.03, green: 0.03, blue: 0.04)
    static let surface = Color(white: 0.09)
    static let text = Color(white: 0.72)
    static let muted = Color(white: 0.45)
    static let accent = Color(red: 0.62, green: 0.56, blue: 0.82)
}

/// A centered message with optional spinner and buttons. Used for loading and error states.
struct StatusView<Actions: View>: View {
    let title: String
    var detail: String?
    var showsSpinner = false
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: Metrics.itemSpacing) {
            if showsSpinner { ProgressView().tint(Theme.muted) }
            Text(title)
                .font(.title2)
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
            if let detail {
                Text(detail).font(.body).foregroundStyle(Theme.muted)
            }
            HStack(spacing: Metrics.sectionSpacing) { actions() }
        }
        .padding(Metrics.screenPadding)
    }
}

extension StatusView where Actions == EmptyView {
    init(title: String, detail: String? = nil, showsSpinner: Bool = false) {
        self.init(title: title, detail: detail, showsSpinner: showsSpinner) { EmptyView() }
    }
}

/// Poster loaded from Plex's photo transcoder and kept in memory.
struct PosterView: View {
    let url: URL?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Theme.surface
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "tv").font(.largeTitle).foregroundStyle(Theme.muted)
            }
        }
        .clipped()
        .task(id: url) {
            guard let url else { return }
            image = await PosterCache.shared.image(for: url)
        }
    }
}

@MainActor
final class PosterCache {
    static let shared = PosterCache()

    private var images: [URL: UIImage] = [:]
    private let session = URLSession(configuration: .ephemeral)

    func image(for url: URL) async -> UIImage? {
        if let cached = images[url] { return cached }
        guard let result = try? await session.data(from: url),
              (result.1 as? HTTPURLResponse)?.statusCode == 200,
              let image = UIImage(data: result.0) else { return nil }
        images[url] = image
        return image
    }
}
