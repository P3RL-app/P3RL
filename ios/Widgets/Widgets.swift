import SwiftUI
import WidgetKit

// The widgets show the pictures P3RL has drawn (see Shared/WidgetStore.swift). A tap opens the app.
@main
struct P3RLWidgets: WidgetBundle {
    var body: some Widget {
        StatsWidget()
        DateWidget()
        StreakWidget()
        PlansWidget()
    }
}

struct StatsWidget: Widget {
    var body: some WidgetConfiguration { configuration("stats", "Social Stats", "Your Charm, Courage and Academics.") }
}

struct DateWidget: Widget {
    var body: some WidgetConfiguration { configuration("date", "Date and Moon", "Today, the days around it and the moon.") }
}

struct StreakWidget: Widget {
    var body: some WidgetConfiguration { configuration("streak", "Day Streak", "How many days in a row you have logged something.") }
}

struct PlansWidget: Widget {
    var body: some WidgetConfiguration { configuration("plans", "Today's Plans", "Your plans, shifts and quests for today.") }
}

private func configuration(_ kind: String, _ name: String, _ about: String) -> some WidgetConfiguration {
    var families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
    if #available(iOS 16.0, *) {
        families.append(.accessoryRectangular)
        if kind != "plans" { families.append(.accessoryCircular) }
    }
    return StaticConfiguration(kind: kind, provider: Provider(kind: kind)) { PictureView(entry: $0) }
        .configurationDisplayName(name)
        .description(about)
        .supportedFamilies(families)
        .edgeToEdge()
}

private extension WidgetConfiguration {
    func edgeToEdge() -> some WidgetConfiguration {
        if #available(iOS 17.0, *) { return contentMarginsDisabled() }
        return self
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let file: String      // empty: ask to open the app
    var sample = false    // a picture that comes with the widget, for the gallery
}

struct Provider: TimelineProvider {
    let kind: String

    private func size(_ family: WidgetFamily) -> String {
        if #available(iOS 16.0, *) {
            if family == .accessoryCircular { return "c" }
            if family == .accessoryRectangular { return "r" }
        }
        return family == .systemSmall ? "s" : family == .systemMedium ? "m" : "l"
    }

    private func entries(_ context: Context) -> [Entry] {
        let now = Date()
        let all = WidgetStore.pictures(kind, size(context.family))
        guard let current = all.lastIndex(where: { $0.from <= now.timeIntervalSince1970 }) else {
            return [context.isPreview ? sample(context) : Entry(date: now, file: "")]
        }
        return all[current...].map { Entry(date: max(now, Date(timeIntervalSince1970: $0.from)), file: $0.file) }
    }

    private func sample(_ context: Context) -> Entry { Entry(date: Date(), file: kind + "_" + size(context.family), sample: true) }

    func placeholder(in context: Context) -> Entry { sample(context) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(entries(context)[0]) }

    // The app reloads the widgets itself whenever something has changed.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: entries(context), policy: .never))
    }
}

struct PictureView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    private var onLockScreen: Bool {
        if #available(iOS 16.0, *) { return family == .accessoryCircular || family == .accessoryRectangular }
        return false
    }

    private var picture: UIImage? {
        if entry.sample { return UIImage(named: entry.file) }
        guard !entry.file.isEmpty else { return nil }
        return WidgetStore.read(entry.file).flatMap(UIImage.init(data:))
    }

    var body: some View {
        content
            #if P3TEST
            .overlay(Text(WidgetStore.about).font(.system(size: 8)).foregroundColor(.white).background(Color.black).padding(6), alignment: .bottom)
            #endif
            .background17(onLockScreen ? .clear : Color(red: 0.035, green: 0.075, blue: 0.18))
    }

    @ViewBuilder private var content: some View {
        if let picture = picture {
            Image(uiImage: picture).resizable().fullColor().aspectRatio(contentMode: onLockScreen ? .fit : .fill)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text("Open P3RL").font(.headline).foregroundColor(.white).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private extension Image {
    // Tinted Home Screens (iOS 18): keep the colors of the theme.
    @ViewBuilder func fullColor() -> some View {
        if #available(iOS 18.0, *) { widgetAccentedRenderingMode(.fullColor) } else { self }
    }
}

private extension View {
    @ViewBuilder func background17(_ color: Color) -> some View {
        if #available(iOS 17.0, *) { containerBackground(color, for: .widget) } else { background(color) }
    }
}
