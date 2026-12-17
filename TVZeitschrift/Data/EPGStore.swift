import SwiftUI
import UserNotifications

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
    @Published var timeMode: TimeMode = .now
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
        loadCache()
    }

    // MARK: - Abgeleitete Werte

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
        return allProgrammes
            .filter { $0.stop > limit && ($0.title.lowercased().contains(t) || ($0.subtitle?.lowercased().contains(t) ?? false)) }
            .sorted { $0.start < $1.start }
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
    }

    private func apply(channels: [Channel], programmes: [Programme]) {
        allChannels = channels.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        var map: [String: [Programme]] = [:]
        for p in programmes { map[p.channelID, default: []].append(p) }
        for k in map.keys { map[k]?.sort { $0.start < $1.start } }
        byChannel = map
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
            content.body = "Beginnt um \(p.start.hm) auf \(channel(p.channelID)?.name ?? "TV")"
            content.sound = .default
            let fire = max(Date().addingTimeInterval(5), p.start.addingTimeInterval(-5 * 60))
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
            let req = UNNotificationRequest(identifier: p.id, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
            try? await center.add(req)
            reminders.insert(p.id)
            if !isWatched(p) { toggleWatch(p) }
        }
        UserDefaults.standard.set(Array(reminders), forKey: "reminders")
    }

    private func save(_ v: [String], _ key: String) { UserDefaults.standard.set(v, forKey: key) }

    func tick() { now = Date() }
}
