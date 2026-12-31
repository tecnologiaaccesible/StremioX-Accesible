import Foundation

enum SourceSections {
    struct Row: Identifiable {
        let id: String
        let label: String
        let stream: CoreStream?
        let major: Bool
    }

    private static let pixels = try! NSRegularExpression(
        pattern: #"\b([3-9]\d{2}|[1-8]\d{3})p\b|\b(2160|1440|1400|1200|1080|728|720|576|480|360)\b"#)

    static func resolution(_ text: String) -> Int {
        let ns = text as NSString
        if let m = pixels.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
            return Int(ns.substring(with: m.range).replacingOccurrences(of: "p", with: "")) ?? 0
        }
        if text.contains("4k") || text.contains("uhd") { return 2160 }
        if text.contains("full hd") || text.contains("fhd") { return 1080 }
        return 0
    }

    static func rows(_ groups: [CoreStreamSourceGroup]) -> [Row] {
        let names = [SXCopy.text("Real-Debrid, lightning, cached", "Real-Debrid, rayo, en caché"), SXCopy.text("Real-Debrid, hourglass, pending", "Real-Debrid, reloj de arena, pendiente"),
                     SXCopy.text("Real-Debrid, unknown status", "Real-Debrid, estado desconocido"), "P2P", SXCopy.text("Other sources", "Otras fuentes")]
        var buckets = [Int:[Int:[Row]]]()
        for group in groups {
            for (index, s) in group.streams.enumerated() {
                let t = StreamRanking.signature(s)
                let category: Int
                if s.isTorrent { category = 3 }
                else if StreamRanking.isRealDebrid(t + " " + group.addon.lowercased()) {
                    if !StreamRanking.isCached(s, t) || t.contains("⌛") { category = 1 }
                    else if t.contains("⚡") || t.contains("rd+") || t.contains("cached") || t.contains("instant") { category = 0 }
                    else { category = 2 }
                } else { category = 4 }
                buckets[category, default: [:]][resolution(t), default: []].append(
                    Row(id: "source-\(group.id)-\(index)", label: group.addon, stream: s, major: false))
            }
        }
        var result = [Row]()
        for category in buckets.keys.sorted() {
            guard let qualities = buckets[category] else { continue }
            result.append(Row(id: "category-\(category)", label: names[category], stream: nil, major: true))
            for q in qualities.keys.sorted(by: >) {
                let label = q == 0 ? SXCopy.text("Unknown quality", "Calidad sin identificar") : (q == 2160 ? "4K, 2160p" : "\(q)p")
                result.append(Row(id: "quality-\(category)-\(q)", label: label, stream: nil, major: false))
                result += qualities[q] ?? []
            }
        }
        return result
    }
}
