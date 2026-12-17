import WidgetKit
import SwiftUI
import UIKit

struct PrimeEntry: TimelineEntry {
    let date: Date
    let day: WidgetDay?
    let logos: [String: Data]

    var heading: String {
        guard let d = day?.date else { return "20:15" }
        return Calendar.current.isDateInToday(d) ? "Heute 20:15" : (Calendar.current.isDateInTomorrow(d) ? "Morgen 20:15" : "20:15")
    }

    static var sample: PrimeEntry {
        let base = Calendar.current.date(bySettingHour: 20, minute: 15, second: 0, of: Date()) ?? Date()
        let items = [("Das Erste", "Tatort", "Krimi"), ("ZDF", "Der Bergdoktor", "Serie"), ("RTL", "Wer wird Millionär?", "Quiz"),
                     ("SAT.1", "Spielfilm", "Komödie"), ("ProSieben", "Joko & Klaas", "Show"), ("VOX", "Die Höhle der Löwen", "Show")]
            .map { WidgetItem(channelID: $0.0, channel: $0.0, start: base, stop: base.addingTimeInterval(5400), title: $0.1, info: $0.2) }
        return PrimeEntry(date: Date(), day: WidgetDay(date: base, items: items), logos: [:])
    }
}

struct PrimeProvider: TimelineProvider {
    func placeholder(in context: Context) -> PrimeEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (PrimeEntry) -> Void) {
        completion(context.isPreview ? .sample : load(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PrimeEntry>) -> Void) {
        let now = Date()
        let cal = Calendar.current
        var dates = [now]
        if let switchTime = cal.date(bySettingHour: 23, minute: 0, second: 0, of: now), switchTime > now { dates.append(switchTime) }
        if let midnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) { dates.append(midnight.addingTimeInterval(60)) }
        let entries = dates.map { load(at: $0) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(3 * 3600))))
    }

    /// Bis 23 Uhr: heutiges Programm, danach das von morgen
    private func load(at date: Date) -> PrimeEntry {
        guard let blob = SharedBridge.read() else { return PrimeEntry(date: date, day: nil, logos: [:]) }
        let cal = Calendar.current
        let target = cal.component(.hour, from: date) >= 23 ? cal.date(byAdding: .day, value: 1, to: date) ?? date : date
        let day = blob.days.first { cal.isDate($0.date, inSameDayAs: target) }
        return PrimeEntry(date: date, day: day, logos: blob.logos)
    }
}

struct PrimeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PrimeEntry

    private var count: Int {
        switch family {
        case .systemSmall: return 3
        case .systemMedium: return 4
        default: return 9
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: family == .systemSmall ? 5 : 6) {
            HStack(spacing: 5) {
                Image(systemName: "tv").font(.caption.weight(.bold))
                Text(entry.heading).font(.system(.subheadline, design: .rounded).weight(.bold))
                Spacer(minLength: 0)
            }
            .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.18, blue: 0.53), Color(red: 0.55, green: 0.36, blue: 0.96)],
                                            startPoint: .leading, endPoint: .trailing))

            if let items = entry.day?.items, !items.isEmpty {
                ForEach(Array(items.prefix(count)), id: \.self) { item in
                    row(item)
                }
                Spacer(minLength: 0)
            } else {
                Spacer()
                Text("App einmal öffnen, um das Programm zu laden.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.09, green: 0.06, blue: 0.16), Color(red: 0.03, green: 0.035, blue: 0.06)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    @ViewBuilder
    private func row(_ item: WidgetItem) -> some View {
        if family == .systemSmall {
            HStack(spacing: 6) {
                logo(item, size: 20)
                Text(item.title).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
            }
        } else {
            HStack(spacing: 8) {
                logo(item, size: family == .systemMedium ? 24 : 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text(item.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                    if family != .systemMedium {
                        Text(item.info).font(.caption2).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Text(item.start.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)))
                    .font(.caption2.monospacedDigit()).foregroundStyle(.white.opacity(0.55))
            }
        }
    }

    private func logo(_ item: WidgetItem, size: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(.white.opacity(0.92))
            if let data = entry.logos[item.channelID], let img = UIImage(data: data) {
                Image(uiImage: img).resizable().scaledToFit().padding(size * 0.12)
            } else {
                Text(String(item.channel.prefix(3)))
                    .font(.system(size: size * 0.32, weight: .heavy, design: .rounded))
                    .foregroundStyle(.black)
            }
        }
        .frame(width: size, height: size)
    }
}

struct PrimeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PrimeWidget", provider: PrimeProvider()) { entry in
            PrimeWidgetView(entry: entry)
        }
        .configurationDisplayName("Heute 20:15")
        .description("Was um 20:15 auf deinen Sendern läuft.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct TVWidgetBundle: WidgetBundle {
    var body: some Widget { PrimeWidget() }
}
