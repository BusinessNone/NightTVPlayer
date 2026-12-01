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

#if os(tvOS)
    private let columns = Array(repeating: GridItem(.fixed(300), spacing: 56), count: 5)
    private let posterWidth: CGFloat? = 300
#else
    private let columns = [GridItem(.adaptive(minimum: 100, maximum: 160), spacing: 16)]
    private let posterWidth: CGFloat? = nil
#endif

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
            .padding(.trailing, Metrics.screenPadding)
        }
        .defaultFocus($focus, model.starredShows.isEmpty ? .openSettings : .surprise)
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                Button {
                    model.play(showKey: nil)
                } label: {
                    HStack(spacing: Metrics.itemSpacing * 2) {
                        Image(systemName: "moon.stars.fill").font(.system(size: surpriseIcon))
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Surprise me").font(.title2)
                            Text("A random sleep show, all night").font(.callout).foregroundStyle(Theme.muted)
                        }
                    }
                    .foregroundStyle(Theme.text)
                    .padding(surprisePadding)
                    .frame(width: surpriseSize?.width, height: surpriseSize?.height, alignment: .leading)
                    .frame(maxWidth: surpriseSize == nil ? .infinity : nil, alignment: .leading)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
                }
                .nightCardStyle()
                .focused($focus, equals: .surprise)

                Text("Sleep shows").font(.headline).foregroundStyle(Theme.muted)

                LazyVGrid(columns: columns, alignment: .leading, spacing: Metrics.sectionSpacing) {
                    ForEach(model.starredShows) { show in
                        VStack(spacing: Metrics.itemSpacing / 2) {
                            Button {
                                model.play(showKey: show.ratingKey)
                            } label: {
                                PosterView(url: posterURL(show))
                                    .frame(width: posterWidth)
                                    .aspectRatio(2 / 3, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .nightCardStyle()
                            .focused($focus, equals: .show(show.ratingKey))
                            Text(show.title)
                                .font(.caption)
                                .foregroundStyle(Theme.muted)
                                .lineLimit(1)
                                .frame(width: posterWidth)
                        }
                    }
                }
            }
            .padding(.horizontal, Metrics.screenPadding)
            .padding(.vertical, Metrics.screenPadding * 0.75)
        }
    }

    private var emptyState: some View {
        VStack(spacing: Metrics.sectionSpacing) {
            if model.showsLoading {
                ProgressView().tint(Theme.muted)
            } else {
                Image(systemName: "moon.zzz").font(.system(size: Metrics.userIcon * 1.2)).foregroundStyle(Theme.muted)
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

#if os(tvOS)
    private let surpriseIcon: CGFloat = 72
    private let surprisePadding: CGFloat = 48
    private let surpriseSize: CGSize? = CGSize(width: 900, height: 260)
#else
    private let surpriseIcon: CGFloat = 40
    private let surprisePadding: CGFloat = 24
    private let surpriseSize: CGSize? = nil
#endif

    private func posterURL(_ show: PlexShow) -> URL? {
        guard let thumb = show.thumb else { return nil }
        return model.library?.posterURL(thumb: thumb)
    }
}
