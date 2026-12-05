import SwiftUI
import WidgetKit

struct CalendarWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    let groupAvailable: Bool
}

struct CalendarWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> CalendarWidgetEntry {
        CalendarWidgetEntry(date: Date(), snapshot: WidgetSnapshot(updatedAt: Date(), releases: [
            WidgetRelease(id: "preview", title: WidgetStore.text("Your next release", "Votre prochaine sortie"), subtitle: WidgetStore.text("Calendar", "Calendrier"), date: Date(), exact: false, link: "scrobr://calendar")
        ]), groupAvailable: true)
    }
    func getSnapshot(in context: Context, completion: @escaping (CalendarWidgetEntry) -> Void) {
        completion(CalendarWidgetEntry(date: Date(), snapshot: WidgetStore.read(), groupAvailable: WidgetStore.fileURL() != nil))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CalendarWidgetEntry>) -> Void) {
        let now = Date()
        let snapshot = WidgetStore.read()
        let entry = CalendarWidgetEntry(date: now, snapshot: snapshot, groupAvailable: WidgetStore.fileURL() != nil)
        // Refresh the displayed next release even when the containing app is closed.
        completion(Timeline(entries: [entry], policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

struct CalendarWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CalendarWidgetEntry
    private var language: String { entry.snapshot?.language ?? "system" }
    private func text(_ english: String, _ french: String) -> String {
        WidgetStore.text(english, french, preference: language)
    }
    private var count: Int { family == .systemSmall ? 1 : (family == .systemMedium ? 3 : 6) }
    private var releases: [WidgetRelease] {
        let today = Calendar.current.startOfDay(for: entry.date)
        return Array((entry.snapshot?.releases ?? []).filter { $0.date >= today }.sorted { $0.date < $1.date }.prefix(count))
    }
    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text("SCROBR · NEXT UP", "SCROBR · À VENIR")).font(.caption2.weight(.bold)).foregroundStyle(Color(red: 0.72, green: 0.68, blue: 1))
            if releases.isEmpty {
                Text(entry.groupAvailable ? text("Open Scrobr to update your calendar", "Ouvrez Scrobr pour actualiser le calendrier") : text("Reinstall keeping the widget extension and App Groups", "Réinstallez en conservant le widget et les App Groups"))
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(releases) { release in
                    Link(destination: URL(string: release.link) ?? URL(string: "scrobr://calendar")!) {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(release.title).font(.subheadline.weight(.semibold)).lineLimit(family == .systemSmall ? 2 : 1)
                                Text(release.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                if family == .systemSmall { dateLabel(release) }
                            }
                            if family != .systemSmall { Spacer(minLength: 4); dateLabel(release) }
                        }
                    }.buttonStyle(.plain)
                }
            }
            Spacer(minLength: 0)
            if let snapshot = entry.snapshot, family == .systemLarge {
                (Text(text("Updated ", "Mis à jour il y a ")) + Text(snapshot.updatedAt, style: .relative) + Text(text(" ago", ""))).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .environment(\.locale, Locale(identifier: WidgetStore.resolvedLanguage(language)))
        .foregroundStyle(.white)
        .widgetURL(releases.first.flatMap { URL(string: $0.link) } ?? URL(string: "scrobr://calendar"))
    }
    @ViewBuilder private func dateLabel(_ release: WidgetRelease) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(release.date, style: .date).font(.caption2)
            if release.exact { Text(release.date, style: .time).font(.caption2).foregroundStyle(.secondary) }
        }
    }
    var body: some View {
        if #available(iOSApplicationExtension 17.0, *) {
            content.containerBackground(for: .widget) { Color(red: 0.08, green: 0.08, blue: 0.11) }
        } else {
            content.padding().background(Color(red: 0.08, green: 0.08, blue: 0.11))
        }
    }
}

@main
struct ScrobrCalendarWidget: Widget {
    let kind = "ScrobrCalendarWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CalendarWidgetProvider()) { entry in
            CalendarWidgetView(entry: entry)
        }
        .configurationDisplayName(WidgetStore.text("Scrobr calendar", "Calendrier Scrobr"))
        .description(WidgetStore.text("Upcoming episodes and movies from your Scrob calendar.", "Prochains épisodes et films de votre calendrier Scrob."))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
