import XCTest
@testable import PermfixCore

final class PermfixCoreTests: XCTestCase {
    var root = ""
    let fm = FileManager.default

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString).path
        try fm.createDirectory(atPath: root, withIntermediateDirectories: true)
    }
    override func tearDown() { try? fm.removeItem(atPath: root) }

    func write(_ path: String, _ mode: mode_t) throws {
        let full = root + "/" + path
        try fm.createDirectory(atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        XCTAssertTrue(fm.createFile(atPath: full, contents: Data()))
        XCTAssertEqual(chmod(full, mode), 0)
    }
    func mode(_ path: String) -> mode_t {
        var info = stat()
        return lstat(root + "/" + path, &info) == 0 ? info.st_mode & 0o7777 : 0
    }
    func defaults() throws -> Data {
        try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/rules.json"))
    }
    func rules(_ game: String) throws -> Rules { try Rules.parse(Data("{\"games\":[\(game)]}".utf8)) }

    func testDefaultRulesFixGameFilesOnly() throws {
        try write("game/.product.db", 0o666)
        try write("game/.build.info", 0o666)
        try write("game/_retail_/WTF/saved.lua", 0o666)
        try write("game/_retail_/Interface/AddOns/A/new.lua", 0o644)
        try write("game/_retail_/Interface/AddOns/A/read.txt", 0o644)
        try write("game/_retail_/Logs/a.log", 0o644)
        try write("game/_retail_/World of Warcraft.app/Contents/x", 0o644)
        try write("game/Data/data/1.lru", 0o644)
        try write("outside.lua", 0o600)
        try write("outside/b.lua", 0o600)
        try fm.createSymbolicLink(atPath: root + "/game/_retail_/link.lua", withDestinationPath: root + "/outside.lua")
        try fm.createSymbolicLink(atPath: root + "/game/_retail_/linkdir", withDestinationPath: root + "/outside")
        try fm.createSymbolicLink(atPath: root + "/game/_linked_", withDestinationPath: root + "/outside")

        let fixer = try XCTUnwrap(Fixer(root: root + "/game", rule: XCTUnwrap(Rules.parse(defaults()).rule(for: "wow_classic"))))
        XCTAssertGreaterThan(fixer.run(dryRun: true).fixed.count, 0)
        XCTAssertEqual(mode("game/_retail_/WTF/saved.lua"), 0o666, "a dry run changes nothing")
        XCTAssertTrue(fixer.run().failed.isEmpty)

        for path in [".build.info", "_retail_", "_retail_/WTF", "_retail_/WTF/saved.lua", "_retail_/Interface/AddOns/A/new.lua"] {
            XCTAssertEqual(mode("game/" + path), 0o777, path)
        }
        for path in ["game/_retail_/Interface/AddOns/A/read.txt", "game/_retail_/Logs/a.log",
                     "game/_retail_/World of Warcraft.app/Contents/x", "game/Data/data/1.lru"] {
            XCTAssertEqual(mode(path), 0o644, path)
        }
        XCTAssertEqual(mode("outside.lua"), 0o600)
        XCTAssertEqual(mode("outside/b.lua"), 0o600)
        XCTAssertTrue(fixer.run().fixed.isEmpty, "nothing left to do")
    }

    func testOnlyRealGameFolders() throws {
        let rule = try XCTUnwrap(Rules.parse(defaults()).rule(for: "wow"))
        XCTAssertNil(Fixer(root: root, rule: rule), "no .product.db")
        XCTAssertNil(Fixer(root: "relative", rule: rule))
    }

    func testRulesStayInsideTheGame() {
        for path in ["../x", "/etc", "a/../../b", "", ".", "a//b"] {
            XCTAssertThrowsError(try rules("{\"name\":\"x\",\"products\":[\"x\"],\"folders\":[\"\(path)\"]}"), path)
        }
        XCTAssertThrowsError(try rules(#"{"name":"x","products":["x"],"mode":"4777"}"#))
        XCTAssertThrowsError(try rules(#"{"name":"x"}"#))
    }

    func testRuleMatching() throws {
        let all = try Rules.parse(defaults())
        XCTAssertNotNil(all.rule(for: "wow"))
        XCTAssertNotNil(all.rule(for: "wowf"))
        XCTAssertNil(all.rule(for: "hs_beta"))
        XCTAssertNil(try rules(#"{"name":"x","products":["wow"],"enabled":false}"#).rule(for: "wow"))
    }

    func testRulesFileFollowsDefaultsUntilEdited() throws {
        let file = RulesFile(folder: URL(fileURLWithPath: root + "/support"))
        let one = Data(#"{"games":[]}"#.utf8), two = Data(#"{"games": []}"#.utf8), edited = Data(#"{"games":[ ]}"#.utf8)
        XCTAssertNotNil(try file.load(defaults: one).note)
        XCTAssertNil(try file.load(defaults: one).note)
        XCTAssertNotNil(try file.load(defaults: two).note)
        XCTAssertEqual(try Data(contentsOf: file.url), two)
        try edited.write(to: file.url)
        XCTAssertNil(try file.load(defaults: one).note)
        XCTAssertEqual(try Data(contentsOf: file.url), edited, "an edited file is never replaced")
        try Data("oops".utf8).write(to: file.url)
        XCTAssertThrowsError(try file.load(defaults: one))
    }

    func testProductDatabase() {
        func field(_ n: UInt8, _ b: [UInt8]) -> [UInt8] { [n << 3 | 2, UInt8(b.count)] + b }
        let settings = field(1, Array("/Games/WoW".utf8)) + [0x18, 0x01] + field(2, Array("us".utf8))
        let db = field(1, field(1, Array("wow".utf8)) + field(2, Array("wow".utf8)) + field(3, settings)) + field(1, field(1, Array("x".utf8)))
        XCTAssertEqual(Installs.parse(Data(db)), [Install(product: "wow", path: "/Games/WoW")])
        XCTAssertEqual(Installs.parse(Data(db.prefix(12))), [])
        XCTAssertEqual(Installs.parse(Data([0xff, 0xff])), [])
    }

    func testAgentLog() {
        let text = """
        [W 2026-12-28 00:55:33.0258] Build marked non-playable for wow: Permissions check failure (2113)
        [I 2026-12-28 01:00:33.0258] Concurrent operation OP_VERSION for 'wow' completed
        [W 2026-12-28 01:00:33.0287] Build marked non-playable for wowf: Permissions check failure (2113)
        [I 2026-12-28 01:00:39.0062] Reservation Created for wowf:OP_UPDATE
        """
        let log = AgentLog(text: text, since: "2026-12-28 01:00:00")
        XCTAssertTrue(log.checked("wow")); XCTAssertFalse(log.checked("wowf"))
        XCTAssertFalse(log.failedPermissions("wow"), "too old"); XCTAssertTrue(log.failedPermissions("wowf"))
        XCTAssertTrue(log.updateStarted("wowf")); XCTAssertFalse(log.updateFinished("wowf"))
        XCTAssertEqual(AgentLog.stamp(Date(timeIntervalSince1970: 0)), "1970-01-01 00:00:00")
    }

    let updater = Updater(api: "https://example.com/latest", page: "https://example.com/releases")!

    func release(_ tag: String, url: String? = nil, digest: String? = "sha256:AB") -> Data {
        let name = "bnet-mac-permfix-\(tag.dropFirst()).zip"
        let asset: [String: Any] = ["name": name, "browser_download_url": url ?? "https://example.com/releases/download/\(tag)/\(name)", "digest": digest ?? NSNull()]
        return try! JSONSerialization.data(withJSONObject: ["tag_name": tag, "assets": [asset]])
    }

    func testFindsOnlyNewerVersions() throws {
        let found = try updater.parse(release("v1.10.0"), current: "1.9.3")
        XCTAssertEqual(found?.version, "1.10.0")
        XCTAssertEqual(found?.page.absoluteString, "https://example.com/releases/tag/v1.10.0")
        XCTAssertEqual(found?.sha256, "ab")
        for current in ["1.10.0", "1.10.1", "2.0.0", "dev"] { XCTAssertNil(try updater.parse(release("v1.10.0"), current: current), current) }
    }

    func testRefusesUnexpectedReleases() {
        XCTAssertThrowsError(try updater.parse(release("v2.0.0", url: "https://elsewhere.com/bnet-mac-permfix-2.0.0.zip"), current: "1.0.0"))
        XCTAssertThrowsError(try updater.parse(release("v2.0.0", digest: nil), current: "1.0.0"))
        XCTAssertThrowsError(try updater.parse(release("v2.0.0-beta"), current: "1.0.0"))
        XCTAssertThrowsError(try updater.parse(Data(#"{"tag_name":"v2.0.0","assets":[]}"#.utf8), current: "1.0.0"))
    }

    func testBadDownloadLeavesTheAppAlone() throws {
        try write("My.app/Contents/old", 0o644)
        let app = URL(fileURLWithPath: root + "/My.app")
        let update = try XCTUnwrap(updater.parse(release("v2.0.0"), current: "1.0.0"))
        XCTAssertThrowsError(try Updater.check(Data("wrong".utf8), update))
        XCTAssertThrowsError(try Updater.replace(app, with: Data("not a zip".utf8), version: "2.0.0"))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: root), ["My.app"])
        XCTAssertTrue(fm.fileExists(atPath: app.path + "/Contents/old"))
        XCTAssertTrue(Updater.canReplace(app))
        XCTAssertFalse(Updater.canReplace(URL(fileURLWithPath: "/private/var/x/AppTranslocation/y/d/My.app")))
    }
}
