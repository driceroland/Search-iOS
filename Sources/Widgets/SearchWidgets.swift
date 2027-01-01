import SwiftUI
import WidgetKit

// The Home Screen's search bar: a quiet capsule like the field in the app.
// A widget can't be typed into, so a tap opens Search ready for the keyboard.
// Medium adds three shortcuts underneath: a private tab, bookmarks and tabs.

@main
struct SearchWidgets: WidgetBundle {
    var body: some Widget {
        SearchWidget()
    }
}

struct SearchEntry: TimelineEntry {
    let date: Date
}

struct SearchProvider: TimelineProvider {
    func placeholder(in context: Context) -> SearchEntry {
        SearchEntry(date: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (SearchEntry) -> Void) {
        completion(SearchEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SearchEntry>) -> Void) {
        completion(Timeline(entries: [SearchEntry(date: .now)], policy: .never))
    }
}

struct SearchWidget: Widget {
    static let kind = "SearchWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: SearchProvider()) { _ in
            SearchWidgetView()
        }
        .configurationDisplayName("Search")
        .description("Search or enter an address.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct SearchWidgetView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode

    /// Clear and Tinted Home Screens use accented rendering: the system removes
    /// the background, makes everything white and gives us glass or tint. Use
    /// white at alpha instead of palette colors so the pills and words stay
    /// readable on it.
    private var accented: Bool { renderingMode == .accented }

    var body: some View {
        Group {
            switch family {
            case .systemMedium:
                medium
            default:
                small
            }
        }
        .widgetURL(WidgetLink.Destination.search.url)
        .containerBackground(for: .widget) { Palette.ground }
    }

    private var small: some View {
        bar("Search", height: 48)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Search")
            .accessibilityHint("Opens Search ready to type")
            .accessibilityAddTraits(.isButton)
    }

    private var medium: some View {
        VStack(spacing: 12) {
            Link(destination: WidgetLink.Destination.search.url) {
                bar("Search or enter an address", height: 56)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Search")
            .accessibilityHint("Opens Search ready to type")

            GeometryReader { geo in
                let room = max(0, geo.size.width - 16)
                HStack(spacing: 8) {
                    // Bookmarks' longer label gets a little more room.
                    shortcut("Private", symbol: "eyeglasses", destination: WidgetLink.Destination.privateTab.url)
                        .frame(width: room * 0.32)
                    shortcut("Bookmarks", symbol: "book", destination: WidgetLink.Destination.bookmarks.url)
                        .frame(width: room * 0.38)
                    shortcut("Tabs", symbol: "square.on.square", destination: WidgetLink.Destination.tabs.url)
                        .frame(width: room * 0.30)
                }
            }
            .frame(height: 46)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func bar(_ label: LocalizedStringKey, height: CGFloat) -> some View {
        HStack(spacing: 10) {
            SearchMark(accented: accented)
            Text(label)
                .font(.system(size: 16))
                .foregroundStyle(accented ? Color.white.opacity(0.78) : Palette.ink.opacity(0.55))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .padding(.leading, 10)
        .padding(.trailing, 14)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
        .background(
            Capsule(style: .continuous)
                .fill(accented ? Color.white.opacity(0.14) : Palette.wash)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(accented ? Color.white.opacity(0.34) : Palette.hairline, lineWidth: 1)
                )
        )
    }

    private func shortcut(_ title: LocalizedStringKey, symbol: String, destination: URL) -> some View {
        Link(destination: destination) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(accented ? Color.white.opacity(0.9) : Palette.ink.opacity(0.66))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(accented ? Color.white.opacity(0.96) : Palette.ink.opacity(0.78))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, minHeight: 46, maxHeight: 46)
            .background(
                Capsule(style: .continuous)
                    .fill(accented ? Color.white.opacity(0.14) : Palette.wash)
                    .overlay(
                        Capsule(style: .continuous)
                            .strokeBorder(accented ? Color.white.opacity(0.25) : Color.clear, lineWidth: 1)
                    )
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// The pill from the app icon, cropped as-is: the S sits left, as it does there.
private struct SearchMark: View {
    let accented: Bool

    var body: some View {
        Group {
            if accented {
                // White pill with the S cut out, the way the system draws marks on glass.
                Image("SearchMarkTemplate")
                    .resizable()
                    .interpolation(.high)
                    .widgetAccentedRenderingMode(.accentedDesaturated)
                    .scaledToFit()
            } else {
                Image("SearchMark")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            }
        }
        .frame(width: 40, height: 18)
    }
}
