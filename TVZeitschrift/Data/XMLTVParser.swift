import Foundation

/// Liest eine XMLTV-Datei (Standardformat für TV-Programmdaten) Stück für Stück ein.
/// Es werden nur die gewünschten Sender und der gewünschte Zeitraum behalten.
final class XMLTVParser: NSObject, XMLParserDelegate {
    private(set) var channels: [Channel] = []
    private(set) var programmes: [Programme] = []

    private var filter: Set<String>?
    private let resolveFilter: (([Channel]) -> Set<String>)?
    private let from: Date
    private let to: Date

    private var text = ""
    private var chID: String?
    private var chName: String?
    private var chLogo: String?

    private var inProgramme = false
    private var pChannel = ""
    private var pStart = Date()
    private var pStop = Date()
    private var pTitle: String?
    private var pSub: String?
    private var pDesc: String?
    private var pCats: [String] = []
    private var pYear: String?
    private var pCountry: String?
    private var pImage: String?
    private var pEpisode: String?
    private var pEpisodeSystem: String?
    private var pDirectors: [String] = []
    private var pActors: [String] = []
    private var pRating: String?
    private var inStar = false
    private var titleLang: String?

    init(filter: Set<String>?, resolveFilter: (([Channel]) -> Set<String>)?, from: Date, to: Date) {
        self.filter = filter
        self.resolveFilter = resolveFilter
        self.from = from
        self.to = to
    }

    func parse(fileURL: URL) throws {
        guard let stream = InputStream(url: fileURL) else { throw EPGError.message("Datei nicht lesbar") }
        let parser = XMLParser(stream: stream)
        parser.delegate = self
        parser.shouldResolveExternalEntities = false
        if !parser.parse() {
            // Abgebrochene Dateien trotzdem nutzen, wenn schon genug gelesen wurde
            if programmes.isEmpty {
                throw EPGError.message("Programmdaten fehlerhaft: \(parser.parserError?.localizedDescription ?? "unbekannt")")
            }
        }
    }

    // MARK: - Zeit „20261217171500 +0100“

    private static let utc = TimeZone(identifier: "UTC")!

    static func date(_ s: String) -> Date? {
        let b = Array(s.utf8)
        guard b.count >= 12 else { return nil }
        func num(_ a: Int, _ l: Int) -> Int? {
            guard a + l <= b.count else { return nil }
            var v = 0
            for i in a..<(a + l) {
                let c = Int(b[i]) - 48
                guard c >= 0, c <= 9 else { return nil }
                v = v * 10 + c
            }
            return v
        }
        guard let y = num(0, 4), let mo = num(4, 2), let d = num(6, 2), let h = num(8, 2), let mi = num(10, 2) else { return nil }
        let sec = num(12, 2) ?? 0
        var offset = 0
        if let sign = b.firstIndex(where: { $0 == 43 || $0 == 45 }), sign >= 12, let oh = num(sign + 1, 2), let om = num(sign + 3, 2) {
            offset = (oh * 3600 + om * 60) * (b[sign] == 45 ? -1 : 1)
        } else if b.count < 15 || !s.contains(" ") {
            // keine Zeitzone: deutsche Ortszeit annehmen
            offset = TimeZone(identifier: "Europe/Berlin")!.secondsFromGMT()
        }
        var dc = DateComponents()
        dc.year = y; dc.month = mo; dc.day = d; dc.hour = h; dc.minute = mi; dc.second = sec
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = utc
        guard let base = cal.date(from: dc) else { return nil }
        return base.addingTimeInterval(TimeInterval(-offset))
    }

    // MARK: - XMLParserDelegate

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        text = ""
        switch name {
        case "channel":
            chID = a["id"]; chName = nil; chLogo = nil
        case "programme":
            if filter == nil, let resolveFilter {
                filter = resolveFilter(channels)
            }
            guard let ch = a["channel"],
                  filter?.contains(ch) ?? true,
                  let s = a["start"].flatMap(Self.date) else { inProgramme = false; return }
            let e = a["stop"].flatMap(Self.date) ?? s.addingTimeInterval(1800)
            guard e > from, s < to else { inProgramme = false; return }
            inProgramme = true
            pChannel = ch; pStart = s; pStop = e
            pTitle = nil; pSub = nil; pDesc = nil; pCats = []; pYear = nil; pCountry = nil
            pImage = nil; pEpisode = nil; pEpisodeSystem = nil; pDirectors = []; pActors = []; pRating = nil
            titleLang = nil
        case "icon":
            guard let src = a["src"], !src.isEmpty else { return }
            if inProgramme { if pImage == nil { pImage = src } }
            else if chID != nil, chLogo == nil { chLogo = src }
        case "title":
            titleLang = a["lang"]
        case "episode-num":
            pEpisodeSystem = a["system"]
        case "star-rating", "rating":
            inStar = name == "star-rating"
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let s = String(data: CDATABlock, encoding: .utf8) { text += s }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = ""
        if inProgramme {
            switch name {
            case "title":
                if pTitle == nil || titleLang == "de" { pTitle = t }
            case "sub-title": if pSub == nil, !t.isEmpty { pSub = t }
            case "desc": if !t.isEmpty, t.count > (pDesc?.count ?? 0) { pDesc = t }
            case "category": if !t.isEmpty, !pCats.contains(t) { pCats.append(t) }
            case "date": if !t.isEmpty { pYear = String(t.prefix(4)) }
            case "country": if pCountry == nil, !t.isEmpty { pCountry = t }
            case "episode-num":
                if !t.isEmpty, pEpisode == nil || pEpisodeSystem == "onscreen" { pEpisode = Self.episodeText(t, system: pEpisodeSystem) }
            case "director": if !t.isEmpty { pDirectors.append(t) }
            case "actor": if !t.isEmpty, pActors.count < 12 { pActors.append(t) }
            case "value": if inStar, pRating == nil, !t.isEmpty { pRating = t }
            case "star-rating": inStar = false
            case "programme":
                inProgramme = false
                guard let title = pTitle, !title.isEmpty else { return }
                let id = "\(pChannel)|\(Int(pStart.timeIntervalSince1970))"
                programmes.append(Programme(id: id, channelID: pChannel, start: pStart, stop: pStop, title: title,
                                            subtitle: pSub, desc: pDesc, categories: pCats, year: pYear,
                                            country: pCountry, image: pImage, episode: pEpisode,
                                            directors: pDirectors, actors: pActors, rating: pRating))
            default: break
            }
        } else {
            switch name {
            case "display-name": if chName == nil, !t.isEmpty { chName = t }
            case "channel":
                if let id = chID {
                    channels.append(Channel(id: id, name: chName ?? id, logo: chLogo))
                }
                chID = nil
            default: break
            }
        }
    }

    /// xmltv_ns „1.4.0/1“ → „Staffel 2, Folge 5“
    static func episodeText(_ t: String, system: String?) -> String {
        guard system == "xmltv_ns" else { return t }
        let parts = t.split(separator: ".", omittingEmptySubsequences: false).map { $0.split(separator: "/").first.map(String.init) ?? "" }
        var out: [String] = []
        if parts.count > 0, let s = Int(parts[0].trimmingCharacters(in: .whitespaces)) { out.append("Staffel \(s + 1)") }
        if parts.count > 1, let e = Int(parts[1].trimmingCharacters(in: .whitespaces)) { out.append("Folge \(e + 1)") }
        return out.isEmpty ? t : out.joined(separator: ", ")
    }
}

enum EPGError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let m): return m }
    }
}

/// Entpackt .gz-Dateien (gzip) mit Apples eingebautem Deflate
enum Gzip {
    static func isGzip(_ d: Data) -> Bool { d.count > 18 && d[d.startIndex] == 0x1f && d[d.startIndex + 1] == 0x8b }

    static func unzip(_ data: Data) throws -> Data {
        let b = [UInt8](data)
        guard b.count > 18, b[0] == 0x1f, b[1] == 0x8b, b[2] == 8 else { throw EPGError.message("Kein gzip") }
        let flags = b[3]
        var i = 10
        if flags & 4 != 0 { i += 2 + Int(b[i]) + Int(b[i + 1]) << 8 }
        if flags & 8 != 0 { while i < b.count, b[i] != 0 { i += 1 }; i += 1 }
        if flags & 16 != 0 { while i < b.count, b[i] != 0 { i += 1 }; i += 1 }
        if flags & 2 != 0 { i += 2 }
        guard i < b.count - 8 else { throw EPGError.message("gzip beschädigt") }
        let raw = Data(b[i..<(b.count - 8)]) as NSData
        return try raw.decompressed(using: .zlib) as Data
    }
}
