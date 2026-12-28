import Foundation

// The channel list of the TV, brought in from an M3U file (Settings → TV channel list): its
// packages, names, logos and order, shown first on Live. Channels of the subscription are kept by
// stream id, so they play with the account signed in here; the others keep their own link.
// The list lives on this device only, one per subscription. Never put a list in the code: the
// repo is public.
final class TvList: ObservableObject {
    static let shared = TvList()

    struct Pack: Codable, Hashable {
        let title: String
        var items: [Item]
    }

    @Published private(set) var packs: [Pack] = []

    private init() { load() }

    var count: Int { packs.reduce(0) { $0 + $1.items.count } }

    // The packages for the player's channel guide; their ids are "tv:<place>".
    var cats: [Cat] { packs.enumerated().map { Cat(id: "tv:\($0.offset)", name: $0.element.title) } }

    // The channels of "tv:<place>"; nil for any other key.
    func items(_ key: String) -> [Item]? {
        guard key.hasPrefix("tv:"), let i = Int(key.dropFirst(3)) else { return nil }
        return packs.indices.contains(i) ? packs[i].items : []
    }

    // The list's channels with every word of [text] in their name, in the list's order.
    func find(_ text: String) -> [Item] {
        let words = Search.norm(text).split(separator: " ").map(String.init)
        return packs.flatMap { $0.items }.filter { i in
            let n = Search.norm(i.name)
            return words.allSatisfy { n.contains($0) }
        }
    }

    private static func file() -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("tvlist" + (Api.account?.tag ?? "") + ".json")
    }

    private func load() {
        packs = TvList.file().flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([Pack].self, from: $0) } ?? []
    }

    // Another subscription came into use.
    func reload() { load() }

    func remove() {
        if let f = TvList.file() { try? FileManager.default.removeItem(at: f) }
        packs = []
    }

    // Reads the file picked in Settings; returns the problem, nil when the list is in.
    func bring(_ url: URL) -> String? {
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: url) else { return "Can't read this file." }
        let p = TvList.parse(String(decoding: d, as: UTF8.self))
        guard !p.isEmpty else { return "No channels found in this file. It should be an M3U list." }
        guard let f = TvList.file(), let out = try? JSONEncoder().encode(p),
              (try? out.write(to: f, options: .atomic)) != nil else { return "Can't save the list on this device." }
        packs = p
        return nil
    }

    // MARK: Reading an M3U

    static func parse(_ text: String) -> [Pack] {
        var order: [String] = []
        var groups: [String: [Item]] = [:]
        var info: String?
        text.enumerateLines { raw, _ in
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("#EXTINF") { info = line; return }
            if line.isEmpty || line.hasPrefix("#") { return }
            guard let i = info else { return }
            info = nil
            let group = attribute("group-title", i) ?? "TV"
            let title = name(i)
            guard !title.isEmpty else { return }
            var it: Item
            if let id = streamId(line) {
                it = Item(kind: .live, sid: id, name: title, icon: http(attribute("tvg-logo", i)), ext: "ts")
            } else if line.hasPrefix("http://") || line.hasPrefix("https://") {
                it = Item(kind: .live, sid: linkId(line), name: title, icon: http(attribute("tvg-logo", i)), ext: nil)
                it.url = line
            } else { return }
            if groups[group] == nil { order.append(group) }
            groups[group, default: []].append(it)
        }
        return order.map { Pack(title: $0, items: groups[$0] ?? []) }
    }

    private static func attribute(_ key: String, _ line: String) -> String? {
        guard let a = line.range(of: key + "=\""),
              let b = line.range(of: "\"", range: a.upperBound..<line.endIndex) else { return nil }
        let v = line[a.upperBound..<b.lowerBound].trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? nil : v
    }

    // What follows the first comma outside quotes.
    private static func name(_ line: String) -> String {
        var quoted = false
        for i in line.indices {
            if line[i] == "\"" { quoted.toggle() }
            if line[i] == "," && !quoted {
                return line[line.index(after: i)...].trimmingCharacters(in: .whitespaces)
            }
        }
        return ""
    }

    // "fire:123" (a list made for FIRE, with no account in it), or a live link of the account in use.
    private static func streamId(_ link: String) -> Int? {
        if link.hasPrefix("fire:") { return Int(link.dropFirst(5)) }
        guard let a = Api.account, let c = URLComponents(string: link) else { return nil }
        var p = c.path.split(separator: "/").map(String.init)
        if p.first == "live" { p.removeFirst() }
        guard p.count == 3, p[0] == a.user, p[1] == a.pass else { return nil }
        return Int(p[2].split(separator: ".").first ?? "")
    }

    // A channel with its own link gets a number made from the link: always the same one, and
    // below zero so it never meets a stream id of the server (FNV-1a).
    private static func linkId(_ link: String) -> Int {
        var h: UInt64 = 0xcbf29ce484222325
        for b in link.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return -Int(h >> 12) - 1
    }
}
