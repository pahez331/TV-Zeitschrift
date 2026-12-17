import Foundation

/// Eine kommende Folge mit Inhalt (Quelle: fernsehserien.de)
struct PreviewEpisode: Codable, Identifiable, Hashable {
    var id: String { url }
    let url: String
    let date: Date
    let number: String?
    let title: String
    let premiere: Bool
    var summary: String?
}

private struct PreviewCache: Codable {
    let loaded: Date
    let episodes: [PreviewEpisode]
}

/// Liest die Sendetermine einer Serie und die Inhalte der einzelnen Folgen.
/// Arbeitet mit dem normalen HTML der Seite – ändert die Seite ihr Aussehen, kann das Einlesen ausfallen.
enum EpisodePreview {
    static let base = "https://www.fernsehserien.de"
    private static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    /// „Gute Zeiten, schlechte Zeiten“ → „gute-zeiten-schlechte-zeiten“
    static func slug(_ title: String) -> String {
        var t = title.lowercased()
        for (a, b) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss"), ("&", "und"), ("é", "e"), ("è", "e")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        var out = ""
        var dash = false
        for c in t {
            if c.isASCII && (c.isLetter || c.isNumber) { out.append(c); dash = false }
            else if !dash && !out.isEmpty { out.append("-"); dash = true }
        }
        while out.hasSuffix("-") { out.removeLast() }
        return out
    }

    static func pageURL(for title: String) -> URL? {
        URL(string: "\(base)/\(slug(title))/sendetermine")
    }

    // MARK: - Laden

    static func load(title: String, force: Bool = false) async throws -> [PreviewEpisode] {
        let s = slug(title)
        let cacheURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("vorschau-\(s).json")
        if !force, let data = try? Data(contentsOf: cacheURL),
           let c = try? JSONDecoder().decode(PreviewCache.self, from: data),
           Date().timeIntervalSince(c.loaded) < 8 * 3600, !c.episodes.isEmpty {
            return c.episodes
        }

        // Sendetermine: Seite 0, 1, 2 (zusammen meist 3–5 Wochen)
        var rows: [PreviewEpisode] = []
        for page in 0..<3 {
            let path = page == 0 ? "/\(s)/sendetermine" : "/\(s)/sendetermine/\(page)"
            guard let html = try? await fetch(base + path) else {
                if page == 0 { throw EPGError.message("Für „\(title)“ wurde keine Vorschau gefunden.") }
                break
            }
            let found = parseAirings(html, slug: s)
            if found.isEmpty { break }
            rows += found
        }

        // Jede Folge nur einmal (Erstausstrahlung bzw. erster Termin), nur Zukunft
        let now = Date().addingTimeInterval(-3 * 3600)
        var seen = Set<String>()
        var episodes: [PreviewEpisode] = []
        for r in rows.sorted(by: { $0.date < $1.date }) where r.date > now && !seen.contains(r.url) {
            seen.insert(r.url)
            episodes.append(r)
        }
        episodes = Array(episodes.prefix(40))
        guard !episodes.isEmpty else { throw EPGError.message("Keine kommenden Folgen gefunden.") }

        // Inhalte parallel holen (max. 6 gleichzeitig)
        let summaries: [String: String] = await withTaskGroup(of: (String, String?).self) { group in
            var result: [String: String] = [:]
            var iterator = episodes.makeIterator()
            func addNext() {
                if let e = iterator.next() {
                    group.addTask { (e.url, try? await summary(for: e.url)) }
                }
            }
            for _ in 0..<6 { addNext() }
            while let pair = await group.next() {
                if let text = pair.1 { result[pair.0] = text }
                addNext()
            }
            return result
        }
        for i in episodes.indices { episodes[i].summary = summaries[episodes[i].url] }

        if let data = try? JSONEncoder().encode(PreviewCache(loaded: Date(), episodes: episodes)) {
            try? data.write(to: cacheURL, options: .atomic)
        }
        return episodes
    }

    private static func fetch(_ url: String) async throws -> String {
        guard let u = URL(string: url) else { throw EPGError.message("Ungültige Adresse") }
        var req = URLRequest(url: u, timeoutInterval: 20)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("de-DE,de;q=0.9", forHTTPHeaderField: "Accept-Language")
        let (data, resp) = try await URLSession.shared.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw EPGError.message("Fehler \(http.statusCode)")
        }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Sendetermine einlesen

    static func parseAirings(_ html: String, slug: String) -> [PreviewEpisode] {
        let pattern = #"<a[^>]*href="([^"]*/\#(slug)/folgen/[^"]+)"[^>]*>(.*?)</a>"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return [] }
        let ns = html as NSString
        var out: [PreviewEpisode] = []
        for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            var href = ns.substring(with: m.range(at: 1))
            if href.hasPrefix("/") { href = base + href }
            let text = plain(ns.substring(with: m.range(at: 2)))
            guard let date = airDate(in: text) else { continue }
            let (number, title) = numberAndTitle(text)
            guard !title.isEmpty else { continue }
            let premiere = text.contains("NEU")
            out.append(PreviewEpisode(url: href, date: date, number: number, title: title, premiere: premiere, summary: nil))
        }
        return out
    }

    /// Erstes „17.12. 19:40“ im Text
    static func airDate(in text: String) -> Date? {
        guard let re = try? NSRegularExpression(pattern: #"(\d{1,2})\.(\d{1,2})\.(\d{2,4})?\s*(\d{1,2}):(\d{2})"#),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func g(_ i: Int) -> Int? {
            guard let r = Range(m.range(at: i), in: text) else { return nil }
            return Int(text[r])
        }
        guard let d = g(1), let mo = g(2), let h = g(4), let mi = g(5) else { return nil }
        let cal = Calendar.current
        let now = Date()
        var year = g(3).map { $0 < 100 ? 2000 + $0 : $0 } ?? cal.component(.year, from: now)
        if g(3) == nil {
            let curMonth = cal.component(.month, from: now)
            if mo < curMonth - 6 { year += 1 }       // Dezember → Januar
            else if mo > curMonth + 6 { year -= 1 }
        }
        return cal.date(from: DateComponents(year: year, month: mo, day: d, hour: h, minute: mi))
    }

    /// „… 8675 8675 Zukunftspläne FREE-TV-NEU (Free-TV-Premiere)“ → ("8675", "Zukunftspläne")
    static func numberAndTitle(_ text: String) -> (String?, String) {
        var number: String?
        var rest = text
        if let re = try? NSRegularExpression(pattern: #"\d{2}:\d{2}(?:\s*[–-]\s*\d{2}:\d{2})?\s+(?:.*?\d{2}:\d{2}\s+)?(\d{1,5})\s+(?:\1\s+)?(.+)$"#),
           let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let r1 = Range(m.range(at: 1), in: text), let r2 = Range(m.range(at: 2), in: text) {
            number = String(text[r1])
            rest = String(text[r2])
        } else if let re = try? NSRegularExpression(pattern: #"\d{2}:\d{2}\s+(.+)$"#),
                  let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  let r = Range(m.range(at: 1), in: text) {
            rest = String(text[r])
        }
        for cut in [" FREE-TV-NEU", " NEU (", " NEU", " (Free-TV", " Wdh."] {
            if let r = rest.range(of: cut) { rest = String(rest[..<r.lowerBound]) }
        }
        return (number, rest.trimmingCharacters(in: .whitespaces))
    }

    // MARK: - Inhalt einer Folge

    static func summary(for url: String) async throws -> String? {
        let html = try await fetch(url)
        // Kurzfassung aus den Meta-Daten als Suchanker
        var meta: String?
        let metaPatterns = [
            #"<meta[^>]+(?:property|name)="(?:og:)?description"[^>]+content="([^"]*)""#,
            #"<meta[^>]+content="([^"]*)"[^>]+(?:property|name)="(?:og:)?description""#,
        ]
        for pat in metaPatterns where meta == nil {
            if let re = try? NSRegularExpression(pattern: pat, options: .caseInsensitive),
               let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               let r = Range(m.range(at: 1), in: html) {
                meta = decode(String(html[r]))
            }
        }
        var anchor = meta ?? ""
        if let colon = anchor.range(of: ": "), anchor.distance(from: anchor.startIndex, to: colon.lowerBound) < 90 {
            anchor = String(anchor[colon.upperBound...])
        }
        anchor = anchor.replacingOccurrences(of: "…", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        let needle = String(anchor.prefix(35))

        // Volltext: den Textblock suchen, der mit der Kurzfassung beginnt
        if needle.count >= 15 {
            let blocks = html
                .replacingOccurrences(of: #"(?s)<(script|style)[^>]*>.*?</\1>"#, with: " ", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: #"</(p|div|section|li|h\d)>"#, with: "\u{1}", options: [.regularExpression, .caseInsensitive])
                .components(separatedBy: "\u{1}")
            for b in blocks {
                let text = plain(b)
                if let r = text.range(of: needle) {
                    let full = String(text[r.lowerBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if full.count >= anchor.count - 5 { return full }
                }
            }
        }
        return anchor.isEmpty ? nil : anchor + " …"
    }

    // MARK: - HTML → Text

    static func plain(_ html: String) -> String {
        let noTags = html
            .replacingOccurrences(of: "<br[^>]*>", with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        let decoded = decode(noTags)
        return decoded.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func decode(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var t = s
        let named = ["&amp;": "&", "&quot;": "\"", "&apos;": "'", "&#39;": "'", "&lt;": "<", "&gt;": ">",
                     "&nbsp;": " ", "&auml;": "ä", "&ouml;": "ö", "&uuml;": "ü", "&Auml;": "Ä", "&Ouml;": "Ö",
                     "&Uuml;": "Ü", "&szlig;": "ß", "&hellip;": "…", "&ndash;": "–", "&mdash;": "—",
                     "&bdquo;": "„", "&ldquo;": "“", "&rdquo;": "”", "&lsquo;": "‘", "&rsquo;": "’", "&eacute;": "é"]
        for (k, v) in named { t = t.replacingOccurrences(of: k, with: v) }
        guard t.contains("&#"), let re = try? NSRegularExpression(pattern: #"&#(x?)([0-9a-fA-F]+);"#) else { return t }
        let ns = t as NSString
        var result = ""
        var last = 0
        for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let hex = ns.substring(with: m.range(at: 1)) == "x"
            let num = ns.substring(with: m.range(at: 2))
            if let v = UInt32(num, radix: hex ? 16 : 10), let u = Unicode.Scalar(v) { result.append(Character(u)) }
            last = m.range.location + m.range.length
        }
        result += ns.substring(from: last)
        return result
    }
}
