import SwiftUI
import NightTVKit

/// Home screen. Focus starts on "Surprise me" so one press of Select starts the night.
struct PickerView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focus: Focus?

    enum Focus: Hashable {
        case surprise
        case show(String)
        case settings
        case openSettings
    }

    private let columns = Array(repeating: GridItem(.fixed(300), spacing: 56), count: 5)

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if model.starredShows.isEmpty {
                emptyState
            } else {
                content
            }
            Button {
                model.screen = .settings
            } label: {
                Image(systemName: "gearshape").font(.title3).foregroundStyle(Theme.muted)
            }
            .focused($focus, equals: .settings)
            .padding(.top, 20)
            .padding(.trailing, 40)
        }
        .defaultFocus($focus, model.starredShows.isEmpty ? .openSettings : .surprise)
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 56) {
                Button {
                    model.play(showKey: nil)
                } label: {
                    HStack(spacing: 32) {
                        Image(systemName: "moon.stars.fill").font(.system(size: 72))
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Surprise me").font(.title2)
                            Text("A random sleep show, all night").font(.callout).foregroundStyle(Theme.muted)
                        }
                    }
                    .foregroundStyle(Theme.text)
                    .padding(48)
                    .frame(width: 900, height: 260, alignment: .leading)
                    .background(Theme.surface)
                }
                .buttonStyle(.card)
                .focused($focus, equals: .surprise)

                Text("Sleep shows").font(.headline).foregroundStyle(Theme.muted)

                LazyVGrid(columns: columns, alignment: .leading, spacing: 64) {
                    ForEach(model.starredShows) { show in
                        VStack(spacing: 16) {
                            Button {
                                model.play(showKey: show.ratingKey)
                            } label: {
                                PosterView(url: posterURL(show))
                                    .frame(width: 300, height: 450)
                            }
                            .buttonStyle(.card)
                            .focused($focus, equals: .show(show.ratingKey))
                            Text(show.title)
                                .font(.caption)
                                .foregroundStyle(Theme.muted)
                                .lineLimit(1)
                                .frame(width: 300)
                        }
                    }
                }
            }
            .padding(.horizontal, 80)
            .padding(.vertical, 60)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 40) {
            if model.showsLoading {
                ProgressView().tint(Theme.muted)
            } else {
                Image(systemName: "moon.zzz").font(.system(size: 96)).foregroundStyle(Theme.muted)
                Text("Pick your sleep shows").font(.title2).foregroundStyle(Theme.text)
                if let error = model.showsError {
                    Text(error).foregroundStyle(Theme.muted)
                }
                Button("Open Settings") { model.screen = .settings }
                    .focused($focus, equals: .openSettings)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func posterURL(_ show: PlexShow) -> URL? {
        guard let thumb = show.thumb else { return nil }
        return model.library?.posterURL(thumb: thumb)
    }
}
