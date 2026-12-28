import CryptoKit
import Foundation

public struct RulesError: Error, CustomStringConvertible {
    public let description: String
}

/// What to fix in one game. Everything in `folders` is fixed except names matching `ignore`.
public struct GameRule: Decodable {
    public let name: String
    /// Battle.net product ids, such as `wow` or `wow_classic`. Wildcards allowed.
    public let products: [String]
    /// Folders inside the game's install folder, fixed with everything in them. Wildcards allowed.
    public let folders: [String]
    /// Single files inside the install folder.
    public let files: [String]
    /// File or folder names to leave alone.
    public let ignore: [String]
    public let mode: mode_t
    public let enabled: Bool

    enum Keys: String, CodingKey { case name, products, folders, files, ignore, mode, enabled }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        name = try c.decode(String.self, forKey: .name)
        products = try c.decode([String].self, forKey: .products)
        folders = try c.decodeIfPresent([String].self, forKey: .folders) ?? []
        files = try c.decodeIfPresent([String].self, forKey: .files) ?? []
        ignore = try c.decodeIfPresent([String].self, forKey: .ignore) ?? []
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        let text = try c.decodeIfPresent(String.self, forKey: .mode) ?? "777"
        guard let value = mode_t(text, radix: 8), value <= 0o777 else {
            throw RulesError(description: "\(name): mode must be between 000 and 777, not \(text)")
        }
        mode = value
        for path in folders + files {
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            if parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) {
                throw RulesError(description: "\(name): \"\(path)\" must be a path inside the game's folder")
            }
        }
    }

    public func covers(product: String) -> Bool { enabled && products.contains { glob($0, product) } }
    public func ignores(_ name: String) -> Bool { ignore.contains { glob($0, name) } }
}

public struct Rules: Decodable {
    public let games: [GameRule]

    public static func parse(_ data: Data) throws -> Rules {
        do { return try JSONDecoder().decode(Rules.self, from: data) }
        catch let error as RulesError { throw error }
        catch { throw RulesError(description: "not valid: \(error)") }
    }

    public func rule(for product: String) -> GameRule? { games.first { $0.covers(product: product) } }
}

public func glob(_ pattern: String, _ text: String) -> Bool { fnmatch(pattern, text, 0) == 0 }

/// The copy in Application Support is the one in use. It is created from the app's defaults, and follows
/// new defaults until someone edits it.
public struct RulesFile {
    public let url: URL
    var stamp: URL { url.deletingLastPathComponent().appendingPathComponent(".default-rules.sha256") }

    public init(folder: URL) { url = folder.appendingPathComponent("rules.json") }

    static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// Returns the rules to use, and a note for the log if something happened to the file.
    public func load(defaults: Data) throws -> (rules: Rules, note: String?) {
        let fm = FileManager.default
        func install() throws {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try defaults.write(to: url, options: .atomic)
            try Data(Self.hash(defaults).utf8).write(to: stamp, options: .atomic)
        }
        guard fm.fileExists(atPath: url.path) else {
            try install()
            return (try Rules.parse(defaults), "created \(url.path)")
        }
        let current = try Data(contentsOf: url)
        let installed = (try? String(contentsOf: stamp, encoding: .utf8)) ?? ""
        if Self.hash(current) == installed, installed != Self.hash(defaults) {
            try install()
            return (try Rules.parse(defaults), "updated rules.json to this version's defaults")
        }
        return (try Rules.parse(current), nil)
    }
}
