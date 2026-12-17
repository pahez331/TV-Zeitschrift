import Foundation
import UIKit

/// Gemeinsamer Speicher von App und Widget
enum AppGroup {
    static let fixedID = "group.de.patrick.tvzeitschrift"

    /// Die Gruppe, die beim Signieren wirklich vergeben wurde (Signierdienste schreiben sie oft um).
    static let resolvedID: String? = {
        var candidates = provisionGroups()
        if let bid = Bundle.main.bundleIdentifier {
            let appID = bid.hasSuffix(".widget") ? String(bid.dropLast(".widget".count)) : bid
            candidates.append("group." + appID)
        }
        candidates.append(fixedID)
        return candidates.first { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil }
    }()

    static var fileURL: URL? {
        resolvedID.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }?
            .appendingPathComponent("widget-2015.json")
    }

    private static func provisionGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return [] }
        let text = String(decoding: data, as: UTF8.self)
        guard let start = text.range(of: "<?xml"), let end = text.range(of: "</plist>", range: start.lowerBound..<text.endIndex)
        else { return [] }
        let plistData = Data(text[start.lowerBound..<end.upperBound].utf8)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let ent = plist["Entitlements"] as? [String: Any],
              let groups = ent["com.apple.security.application-groups"] as? [String] else { return [] }
        return groups.filter { !$0.contains("*") }
    }
}

/// Was das Widget anzeigt: die 20:15-Sendungen von heute und morgen
struct WidgetItem: Codable, Hashable {
    var channelID: String
    var channel: String
    var start: Date
    var stop: Date
    var title: String
    var info: String
}

struct WidgetDay: Codable, Hashable {
    var date: Date
    var items: [WidgetItem]
}

struct WidgetBlob: Codable {
    var updated: Date
    var days: [WidgetDay]
    var logos: [String: Data]
}

/// Datei in der App-Gruppe, ersatzweise eine eigene benannte Zwischenablage
enum SharedBridge {
    static let name = UIPasteboard.Name("de.patrick.tvzeitschrift.share")
    static let type = "de.patrick.tvzeitschrift.widget"

    static func write(_ blob: WidgetBlob) {
        guard let data = try? JSONEncoder().encode(blob) else { return }
        if let url = AppGroup.fileURL { try? data.write(to: url, options: .atomic) }
        UIPasteboard(name: name, create: true)?.setData(data, forPasteboardType: type)
    }

    static func read() -> WidgetBlob? {
        let dec = JSONDecoder()
        if let url = AppGroup.fileURL, let data = try? Data(contentsOf: url),
           let blob = try? dec.decode(WidgetBlob.self, from: data) { return blob }
        guard let data = UIPasteboard(name: name, create: false)?.data(forPasteboardType: type) else { return nil }
        return try? dec.decode(WidgetBlob.self, from: data)
    }
}
