import SwiftUI
import UserNotifications
import WidgetKit
import UIKit

enum LoadState: Equatable {
    case idle
    case loading(String)
    case failed(String)
}

/// Gewählter Zeitpunkt in der Programmansicht
enum TimeMode: Equatable {
    case now
    case at(Date)
}

struct EPGSource: Hashable {
    let name: String
    let url: String
}

private struct CacheFile: Codable {
    var channels: [Channel]
    var programmes: [Programme]
    var updated: Date
    var source: String
}

@MainActor
final class EPGStore: ObservableObject {
    static let sources: [EPGSource] = [
        EPGSource(name: "iptv-epg.org – Deutschland", url: "https://iptv-epg.org/files/epg-de.xml"),
        EPGSource(name: "epgshare01 – Deutschland", url: "https://epgshare01.online/epgshare01/epg_ripper_DE1.xml.gz"),
    ]

    @Published private(set) var allChannels: [Channel] = []
    @Published private(set) var byChannel: [String: [Programme]] = [:]
    @Published var selectedIDs: [String] { didSet { save(selectedIDs, "selectedIDs") } }
    @Published var state: LoadState = .idle
    @Published private(set) var lastUpdate: Date?
    @Published var now = Date()
    @Published var timeMode: TimeMode = .now { didSet { markSync(origin: nil); syncTime = nil } }
    /// Wann/wer zuletzt gewischt hat – damit mitlaufende Zeilen nicht selbst die Zeit verstellen
    private(set) var syncStamp = Date.distantPast
    private(set) var syncOrigin: String?
    func markSync(origin: String?) { syncStamp = Date(); syncOrigin = origin }
    func isFollowerMoving(_ channelID: String) -> Bool {
        syncOrigin != channelID && Date().timeIntervalSince(syncStamp) < 0.9
    }
    /// Zeitpunkt, zu dem eine Zeile gewischt wurde – alle Zeilen laufen mit
    @Published var syncTime: Date?
    /// Serien/Sendungen, an die immer erinnert wird (kleingeschriebene Titel)
    @Published private(set) var followed: [String] = []
    @Published var leadMinutes: Int { didSet { UserDefaults.standard.set(leadMinutes, forKey: "leadMinutes") } }
    @Published private(set) var watchlist: [Programme] = []
    @Published private(set) var reminders: Set<String> = []

    @Published var sourceURL: String { didSet { UserDefaults.standard.set(sourceURL, forKey: "sourceURL") } }
    @Published var days: Int { didSet { UserDefaults.standard.set(days, forKey: "days") } }

    private var lastParsedSelection: [String] = []

    init() {
        let ud = UserDefaults.standard
        selectedIDs = ud.stringArray(forKey: "selectedIDs") ?? []
        sourceURL = ud.string(forKey: "sourceURL") ?? Self.sources[0].url
        let d = ud.integer(forKey: "days")
        days = d == 0 ? 4 : d
        if let data = ud.data(forKey: "watchlist"), let w = try? JSONDecoder().decode([Programme].self, from: data) {
            watchlist = w.filter { $0.stop > Date().addingTimeInterval(-86400) }
        }
        reminders = Set(ud.stringArray(forKey: "reminders") ?? [])
        followed = ud.stringArray(forKey: "followed") ?? []
        leadMinutes = ud.object(forKey: "leadMinutes") as? Int ?? 5
        loadCache()
    }

    // MARK: - Abgeleitete Werte

    /// Angezeigte Zeit (gewischte Zeit oder gewählte Zeit)
    var shownTime: Date { syncTime ?? refTime }

    var refTime: Date {
        switch timeMode {
        case .now: return now
        case .at(let d): return d
        }
    }

    var channels: [Channel] {
        let map = Dictionary(allChannels.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return selectedIDs.compactMap { map[$0] }
    }

    func channel(_ id: String) -> Channel? { allChannels.first { $0.id == id } }

    func programmes(for ch: String) -> [Programme] { byChannel[ch] ?? [] }

    func programme(on ch: String, at d: Date) -> Programme? {
        programmes(for: ch).first { $0.isRunning(at: d) }
    }

    /// Laufende Sendung + die nächsten
    func lineup(on ch: String, at d: Date, count: Int = 6) -> [Programme] {
        let list = programmes(for: ch)
        guard let idx = list.firstIndex(where: { $0.stop > d }) else { return [] }
        return Array(list[idx..<min(list.count, idx + count)])
    }

    func next(after p: Programme) -> Programme? {
        programmes(for: p.channelID).first { $0.start >= p.stop }
    }

    func day(on ch: String, _ date: Date) -> [Programme] {
        let (s, e) = tvDay(date)
        return programmes(for: ch).filter { $0.stop > s && $0.start < e }
    }

    /// Fernsehtag 05:00 bis 05:00
    func tvDay(_ date: Date) -> (Date, Date) {
        let cal = Calendar.current
        var start = cal.date(bySettingHour: 5, minute: 0, second: 0, of: date) ?? date
        if date < start { start = cal.date(byAdding: .day, value: -1, to: start) ?? start }
        return (start, start.addingTimeInterval(86400))
    }

    var allProgrammes: [Programme] {
        selectedIDs.flatMap { byChannel[$0] ?? [] }
    }

    var availableDays: [Date] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0..<max(1, days)).compactMap { cal.date(byAdding: .day, value: $0, to: today) }
    }

    func search(_ q: String) -> [Programme] {
        let t = q.trimmingCharacters(in: .whitespaces).lowercased()
        guard t.count >= 2 else { return [] }
        let limit = Date().addingTimeInterval(-3600)
        let compact = !t.contains(" ") && t.count <= 6
        return allProgrammes
            .filter { p in
                guard p.stop > limit else { return false }
                let title = p.title.lowercased()
                if title.contains(t) || (p.subtitle?.lowercased().contains(t) ?? false) { return true }
                // Abkürzungen wie „gzsz“ → „Gute Zeiten, schlechte Zeiten“
                return compact && Self.initials(title) == t
            }
            .sorted { $0.start < $1.start }
    }

    static func initials(_ s: String) -> String {
        String(s.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).compactMap(\.first))
    }

    func otherAirings(of p: Programme) -> [Programme] {
        allProgrammes.filter { $0.title == p.title && $0.id != p.id && $0.stop > Date() }
            .sorted { $0.start < $1.start }
    }

    // MARK: - Laden

    private var cacheDir: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }
    private var rawURL: URL { cacheDir.appendingPathComponent("epg-raw.xml") }
    private var jsonURL: URL { cacheDir.appendingPathComponent("epg.json") }

    private func loadCache() {
        guard let data = try? Data(contentsOf: jsonURL),
              let c = try? JSONDecoder().decode(CacheFile.self, from: data) else { return }
        apply(channels: c.channels, programmes: c.programmes)
        lastUpdate = c.updated
        lastParsedSelection = selectedIDs
    }

    var needsRefresh: Bool {
        guard let l = lastUpdate, !byChannel.isEmpty else { return true }
        return Date().timeIntervalSince(l) > 6 * 3600
    }

    func refreshIfNeeded() async {
        if needsRefresh { await refresh() }
    }

    func refresh() async {
        if case .loading = state { return }
        guard let url = URL(string: sourceURL.trimmingCharacters(in: .whitespaces)) else {
            state = .failed("Die Adresse der Programmquelle ist ungültig."); return
        }
        state = .loading("Programm wird geladen …")
        do {
            var req = URLRequest(url: url, timeoutInterval: 120)
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                         forHTTPHeaderField: "User-Agent")
            let (tmp, resp) = try await URLSession.shared.download(for: req)
            if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw EPGError.message("Programmquelle antwortet mit Fehler \(http.statusCode).")
            }
            state = .loading("Programm wird aufbereitet …")
            let raw = rawURL
            try await Task.detached(priority: .userInitiated) {
                let fm = FileManager.default
                try? fm.removeItem(at: raw)
                let head = (try? FileHandle(forReadingFrom: tmp).read(upToCount: 4)) ?? Data()
                if head.count >= 2, head[head.startIndex] == 0x1f, head[head.startIndex + 1] == 0x8b {
                    let data = try Data(contentsOf: tmp)
                    try Gzip.unzip(data).write(to: raw)
                } else {
                    try fm.moveItem(at: tmp, to: raw)
                }
            }.value
            try await parseRaw()
            state = .idle
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Nach Änderung der Senderliste neu einlesen (ohne neu herunterzuladen)
    func applySelectionIfNeeded() async {
        guard selectedIDs != lastParsedSelection else { return }
        let missing = selectedIDs.contains { byChannel[$0] == nil }
        if !missing {
            lastParsedSelection = selectedIDs
            saveCache()
            await afterDataChange()
            return
        }
        guard FileManager.default.fileExists(atPath: rawURL.path) else { await refresh(); return }
        state = .loading("Sender werden geladen …")
        do { try await parseRaw(); state = .idle } catch { state = .failed(error.localizedDescription) }
    }

    private func parseRaw() async throws {
        let raw = rawURL
        let sel = selectedIDs
        let from = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-6 * 3600)
        let to = from.addingTimeInterval(TimeInterval(days) * 86400 + 12 * 3600)
        let result: ([Channel], [Programme], [String]) = try await Task.detached(priority: .userInitiated) {
            var chosen = sel
            let parser = XMLTVParser(filter: sel.isEmpty ? nil : Set(sel),
                                     resolveFilter: { chans in Set(DefaultChannels.pick(from: chans)) },
                                     from: from, to: to)
            try parser.parse(fileURL: raw)
            if chosen.isEmpty { chosen = DefaultChannels.pick(from: parser.channels) }
            return (parser.channels, parser.programmes, chosen)
        }.value
        guard !result.0.isEmpty else { throw EPGError.message("Die Programmquelle enthält keine Sender.") }
        if selectedIDs.isEmpty { selectedIDs = result.2 }
        apply(channels: result.0, programmes: result.1)
        lastUpdate = Date()
        lastParsedSelection = selectedIDs
        saveCache()
        await afterDataChange()
    }

    /// Widget füttern und Serien-Erinnerungen neu planen
    func afterDataChange() async {
        await writeWidget()
        await rescheduleFollowed()
    }

    private func apply(channels: [Channel], programmes: [Programme]) {
        let channels = channels.map { c -> Channel in var c = c; c.name = Self.cleanName(c.name); return c }
        allChannels = channels.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        var map: [String: [Programme]] = [:]
        for p in programmes { map[p.channelID, default: []].append(p) }
        for k in map.keys { map[k]?.sort { $0.start < $1.start } }
        byChannel = map
    }

    /// „DE - Das Erste“ → „Das Erste“
    static func cleanName(_ n: String) -> String {
        var s = n
        if let r = s.range(of: #"^[A-Z]{2}\s*[-:|]\s*"#, options: .regularExpression) { s.removeSubrange(r) }
        for suffix in [" HD", " DE"] where s.hasSuffix(suffix) { s.removeLast(suffix.count) }
        return s.isEmpty ? n : s
    }

    private func saveCache() {
        let c = CacheFile(channels: allChannels, programmes: Array(byChannel.values.joined()),
                          updated: lastUpdate ?? Date(), source: sourceURL)
        let url = jsonURL
        Task.detached(priority: .background) {
            if let data = try? JSONEncoder().encode(c) { try? data.write(to: url, options: .atomic) }
        }
    }

    // MARK: - Merkliste & Erinnerungen

    func isWatched(_ p: Programme) -> Bool { watchlist.contains { $0.id == p.id } }

    func toggleWatch(_ p: Programme) {
        if let i = watchlist.firstIndex(where: { $0.id == p.id }) { watchlist.remove(at: i) }
        else { watchlist.append(p); watchlist.sort { $0.start < $1.start } }
        if let data = try? JSONEncoder().encode(watchlist) { UserDefaults.standard.set(data, forKey: "watchlist") }
    }

    func hasReminder(_ p: Programme) -> Bool { reminders.contains(p.id) }

    func toggleReminder(_ p: Programme) async {
        let center = UNUserNotificationCenter.current()
        if reminders.contains(p.id) {
            center.removePendingNotificationRequests(withIdentifiers: [p.id])
            reminders.remove(p.id)
        } else {
            let ok = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard ok else { state = .failed("Mitteilungen sind für die App nicht erlaubt (Einstellungen → Mitteilungen)."); return }
            let content = UNMutableNotificationContent()
            content.title = p.title
            content.body = reminderText(p)
            content.sound = .default
            try? await center.add(request(for: p, id: p.id, content: content))
            reminders.insert(p.id)
            if !isWatched(p) { toggleWatch(p) }
        }
        UserDefaults.standard.set(Array(reminders), forKey: "reminders")
    }

    private func reminderText(_ p: Programme) -> String {
        let ch = channel(p.channelID)?.name ?? "TV"
        let head = leadMinutes == 0 ? "Jetzt auf \(ch)" : "Um \(p.start.hm) auf \(ch)"
        if let s = p.subtitle { return "\(head) – \(s)" }
        return head
    }

    private func request(for p: Programme, id: String, content: UNNotificationContent) -> UNNotificationRequest {
        let fire = max(Date().addingTimeInterval(5), p.start.addingTimeInterval(TimeInterval(-leadMinutes * 60)))
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
        return UNNotificationRequest(identifier: id, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
    }

    // MARK: - Serien-Erinnerung (alle Folgen)

    func isFollowed(_ title: String) -> Bool { followed.contains(title.lowercased()) }

    func toggleFollow(_ title: String) async {
        let key = title.lowercased()
        if let i = followed.firstIndex(of: key) {
            followed.remove(at: i)
        } else {
            let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
            guard ok else { state = .failed("Mitteilungen sind für die App nicht erlaubt (Einstellungen → Mitteilungen)."); return }
            followed.append(key)
        }
        UserDefaults.standard.set(followed, forKey: "followed")
        await rescheduleFollowed()
    }

    /// Kommende Termine der gemerkten Serien
    func followedAirings() -> [Programme] {
        let now = Date()
        let keys = Set(followed)
        return allProgrammes.filter { $0.start > now && keys.contains($0.title.lowercased()) }.sorted { $0.start < $1.start }
    }

    func rescheduleFollowed() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("follow|") })
        guard !followed.isEmpty else { return }
        // iOS erlaubt max. 64 geplante Mitteilungen – die nächsten 50 reichen
        for p in followedAirings().filter({ !reminders.contains($0.id) }).prefix(50) {
            let content = UNMutableNotificationContent()
            content.title = p.title
            content.body = reminderText(p)
            content.sound = .default
            try? await center.add(request(for: p, id: "follow|" + p.id, content: content))
        }
    }

    func rescheduleEverything() async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        for p in watchlist where reminders.contains(p.id) && p.start > Date() {
            let content = UNMutableNotificationContent()
            content.title = p.title
            content.body = reminderText(p)
            content.sound = .default
            try? await center.add(request(for: p, id: p.id, content: content))
        }
        await rescheduleFollowed()
    }

    // MARK: - Widget (20:15)

    private var logoCache: [String: Data] = [:]

    func primetime(on day: Date) -> [Programme] {
        let cal = Calendar.current
        guard let a = cal.date(bySettingHour: 20, minute: 0, second: 0, of: day),
              let b = cal.date(bySettingHour: 20, minute: 31, second: 0, of: day) else { return [] }
        return channels.compactMap { ch in
            store_first(ch.id) { $0.start >= a && $0.start < b }
                ?? store_first(ch.id) { $0.isRunning(at: a.addingTimeInterval(15 * 60)) }
        }
    }

    private func store_first(_ ch: String, _ f: (Programme) -> Bool) -> Programme? {
        programmes(for: ch).first(where: f)
    }

    func writeWidget() async {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var days: [WidgetDay] = []
        for off in 0..<2 {
            guard let d = cal.date(byAdding: .day, value: off, to: today) else { continue }
            let items = primetime(on: d).map {
                WidgetItem(channelID: $0.channelID, channel: channel($0.channelID)?.name ?? "",
                           start: $0.start, stop: $0.stop, title: $0.title, info: $0.genreLine)
            }
            days.append(WidgetDay(date: d, items: items))
        }
        for ch in channels.prefix(12) where logoCache[ch.id] == nil {
            guard let s = ch.logo, let url = URL(string: s),
                  let res = try? await URLSession.shared.data(from: url),
                  let img = UIImage(data: res.0) else { continue }
            let size = CGSize(width: 64, height: 64)
            let small = UIGraphicsImageRenderer(size: size).image { _ in
                let r = min(size.width / img.size.width, size.height / img.size.height)
                let w = img.size.width * r, h = img.size.height * r
                img.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
            }
            logoCache[ch.id] = small.pngData()
        }
        let ids = Set(channels.prefix(12).map(\.id))
        SharedBridge.write(WidgetBlob(updated: Date(), days: days, logos: logoCache.filter { ids.contains($0.key) }))
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func save(_ v: [String], _ key: String) { UserDefaults.standard.set(v, forKey: key) }

    func tick() { now = Date() }
}
