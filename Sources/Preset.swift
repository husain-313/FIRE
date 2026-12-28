import Foundation

// A personal copy of the app can carry its subscription and channel list: Preset.json and
// Preset.m3u, put into Fire.app by hand after the build. The repo and its releases never have
// them (the repo is public), and without them nothing here runs.
enum Preset {
    private struct Login: Decodable {
        let stamp: String       // a new one makes the app take the files again
        let name: String?
        let server: String
        let user: String
        let pass: String
    }

    private static let key = "fire.preset"

    // Before anything reads the account: signs in and brings the list in, once per stamp.
    static func apply() {
        guard let f = Bundle.main.url(forResource: "Preset", withExtension: "json"),
              let d = try? Data(contentsOf: f),
              let p = try? JSONDecoder().decode(Login.self, from: d) else { return }
        let list = Account.list
        guard list.isEmpty || UserDefaults.standard.string(forKey: key) != p.stamp else { return }
        let server = Account.normalize(p.server)
        var a: Account
        if let old = list.first(where: { $0.user == p.user && $0.pass == p.pass }) {
            // Already signed in here: its favourites and progress stay.
            a = old.on(server)
        } else {
            a = Account(server: server, user: p.user, pass: p.pass)
            if !list.isEmpty { a.id = String(UUID().uuidString.prefix(8)).lowercased() }
            if let n = p.name, !n.isEmpty { a.name = n }
        }
        Account.put(a)
        Account.setCurrent(a)
        Api.account = a
        if let m = Bundle.main.url(forResource: "Preset", withExtension: "m3u") {
            guard TvList.shared.bring(m) == nil else { return }
            Hidden.shared.mineOnly = true
        }
        UserDefaults.standard.set(p.stamp, forKey: key)
    }
}
