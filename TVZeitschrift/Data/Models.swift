import SwiftUI

struct Channel: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var logo: String?
}

struct Programme: Codable, Identifiable, Hashable {
    let id: String
    let channelID: String
    let start: Date
    let stop: Date
    let title: String
    var subtitle: String?
    var desc: String?
    var categories: [String] = []
    var year: String?
    var country: String?
    var image: String?
    var episode: String?
    var directors: [String] = []
    var actors: [String] = []
    var rating: String?

    var duration: TimeInterval { max(60, stop.timeIntervalSince(start)) }
    func isRunning(at d: Date) -> Bool { start <= d && d < stop }
    func progress(at d: Date) -> Double { max(0, min(1, d.timeIntervalSince(start) / duration)) }

    var genre: Genre { Genre.classify(categories: categories, title: title) }

    /// z. B. „Boulevardmagazin, D 2026“
    var genreLine: String {
        var parts: [String] = []
        if let c = categories.first(where: { !$0.isEmpty }) { parts.append(c) }
        let tail = [country, year].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        if !tail.isEmpty { parts.append(tail) }
        return parts.isEmpty ? genre.rawValue : parts.joined(separator: ", ")
    }

    /// Bewertung als Zahl 0…1, falls die Quelle eine liefert (z. B. „4/5“)
    var score: Double? {
        guard let r = rating else { return nil }
        let p = r.split(separator: "/").compactMap { Double($0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")) }
        if p.count == 2, p[1] > 0 { return p[0] / p[1] }
        return nil
    }

    var isTip: Bool { (score ?? 0) >= 0.7 }
}

enum Genre: String, CaseIterable, Identifiable, Codable {
    case film = "Spielfilm"
    case serie = "Serie"
    case doku = "Doku"
    case sport = "Sport"
    case news = "Nachrichten"
    case kinder = "Kinder"
    case show = "Show"
    case magazin = "Magazin"
    case sonstiges = "Sonstiges"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .film: return "film"
        case .serie: return "rectangle.stack.fill"
        case .doku: return "globe.europe.africa.fill"
        case .sport: return "sportscourt.fill"
        case .news: return "newspaper.fill"
        case .kinder: return "teddybear.fill"
        case .show: return "sparkles.tv.fill"
        case .magazin: return "text.bubble.fill"
        case .sonstiges: return "tv"
        }
    }

    var color: Color {
        switch self {
        case .film: return Color(hex: 0xFF2D87)
        case .serie: return Color(hex: 0x8B5CF6)
        case .doku: return Color(hex: 0x10B981)
        case .sport: return Color(hex: 0xF97316)
        case .news: return Color(hex: 0x3B82F6)
        case .kinder: return Color(hex: 0xFACC15)
        case .show: return Color(hex: 0xEC4899)
        case .magazin: return Color(hex: 0x22D3EE)
        case .sonstiges: return Color(hex: 0x64748B)
        }
    }

    private static let rules: [(Genre, [String])] = [
        (.serie, ["serie", "series", "soap", "sitcom", "telenovela", "episode"]),
        (.news, ["nachricht", "news", "tagesschau", "wetter", "politik"]),
        (.sport, ["sport", "fußball", "fussball", "football", "soccer", "tennis", "formel", "bundesliga", "handball", "biathlon", "ski", "boxen", "darts"]),
        (.kinder, ["kinder", "kids", "children", "zeichentrick", "jugend", "cartoon"]),
        (.doku, ["doku", "documentary", "reportage", "natur", "wissen", "geschichte", "history", "tier", "reise", "nature"]),
        (.magazin, ["magazin", "magazine", "ratgeber", "verbraucher", "boulevard"]),
        (.show, ["show", "quiz", "unterhaltung", "entertainment", "talk", "musik", "music", "comedy", "kabarett", "reality", "game"]),
        (.film, ["film", "movie", "thriller", "komödie", "comedy-drama", "drama", "krimi", "western", "action", "horror", "abenteuer", "romanze", "fantasy", "science", "melodram", "liebes"]),
    ]

    static func classify(categories: [String], title: String) -> Genre {
        let hay = categories.joined(separator: " ").lowercased()
        if !hay.isEmpty {
            for (g, keys) in rules where keys.contains(where: { hay.contains($0) }) { return g }
        }
        let t = title.lowercased()
        if t.hasPrefix("tagesschau") || t.hasPrefix("heute") || t.contains("nachrichten") || t.contains("newstime") { return .news }
        return .sonstiges
    }
}

/// Bekannte Sender, die beim ersten Start vorausgewählt werden (Reihenfolge = Senderliste)
enum DefaultChannels {
    static let aliases: [[String]] = [
        ["daserste", "ard", "erstes"], ["zdf"], ["rtl"], ["sat1"], ["prosieben", "pro7"],
        ["vox"], ["kabeleins", "kabel1"], ["rtlzwei", "rtl2"], ["3sat", "dreisat"], ["arte"],
        ["swrbw", "swrfernsehenbw", "swr", "swrfernsehen"], ["zdfneo"], ["one", "einsfestival"],
        ["sixx"], ["superrtl", "toggoplus"], ["ntv"], ["welt", "weltn24"], ["phoenix"],
        ["tagesschau24"], ["dmax"], ["nitro", "rtlnitro"], ["prosiebenmaxx"], ["sat1gold"],
        ["kabeleinsdoku"], ["tele5"], ["zdfinfo"], ["kika"], ["br", "brfernsehen", "brsued"],
        ["wdr", "wdrfernsehen"], ["ndr", "ndrfernsehen"], ["hr", "hrfernsehen"], ["mdr", "mdrfernsehen"],
    ]

    static func norm(_ s: String) -> String {
        var t = s.lowercased()
            .replacingOccurrences(of: "ä", with: "ae")
            .replacingOccurrences(of: "ö", with: "oe")
            .replacingOccurrences(of: "ü", with: "ue")
            .replacingOccurrences(of: "ß", with: "ss")
            .replacingOccurrences(of: ".", with: "")
        t = t.filter { $0.isLetter || $0.isNumber }
        for suffix in ["hd", "deutschland"] where t.hasSuffix(suffix) && t.count > suffix.count + 1 {
            t.removeLast(suffix.count)
        }
        return t
    }

    static func keys(of ch: Channel) -> Set<String> {
        let idPrefix = ch.id.split(separator: ".").first.map(String.init) ?? ch.id
        return [norm(ch.name), norm(idPrefix)]
    }

    static func pick(from channels: [Channel]) -> [String] {
        var result: [String] = []
        let keyed = channels.map { ($0, keys(of: $0)) }
        for group in aliases {
            if let hit = keyed.first(where: { pair in group.contains(where: { pair.1.contains($0) }) && !result.contains(pair.0.id) }) {
                result.append(hit.0.id)
            }
        }
        if result.count < 5 { return Array(channels.prefix(25).map(\.id)) }
        return result
    }
}

/// Wo man Sender online schauen kann
enum LiveLinks {
    static func url(for channel: Channel) -> URL? {
        let n = DefaultChannels.keys(of: channel)
        func has(_ k: String...) -> Bool { k.contains(where: { n.contains($0) }) }
        if has("daserste", "ard", "one", "tagesschau24", "swr", "swrbw", "br", "wdr", "ndr", "hr", "mdr", "phoenix", "kika") {
            return URL(string: "https://www.ardmediathek.de/live")
        }
        if has("zdf", "zdfneo", "zdfinfo") { return URL(string: "https://www.zdf.de/live-tv") }
        if has("3sat") { return URL(string: "https://www.3sat.de/programm") }
        if has("arte") { return URL(string: "https://www.arte.tv/de/live/") }
        if has("rtl", "vox", "rtlzwei", "ntv", "nitro", "superrtl") { return URL(string: "https://plus.rtl.de/video-tv/live-tv") }
        if has("prosieben", "sat1", "kabeleins", "sixx", "prosiebenmaxx", "sat1gold", "kabeleinsdoku") {
            return URL(string: "https://www.joyn.de/play/live-tv")
        }
        if has("welt") { return URL(string: "https://www.welt.de/tv-programm-live-stream/") }
        return nil
    }
}
