import AppKit
import PermfixCore

let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
let arguments = Set(CommandLine.arguments.dropFirst())
let home = FileManager.default.homeDirectoryForCurrentUser
let logURL = home.appendingPathComponent("Library/Logs/bnet-mac-permfix.log")
let battleNetID = "net.battle.app"
let logTime = DateFormatter()
logTime.locale = Locale(identifier: "en_US_POSIX")
logTime.dateFormat = "yyyy-MM-dd HH:mm:ss"

func log(_ message: String) {
    let time = logTime.string(from: Date())
    let line = "\(time) \(message)\n"
    print(line, terminator: "")
    let size = ((try? FileManager.default.attributesOfItem(atPath: logURL.path))?[.size] as? Int) ?? 0
    if size > 1_000_000 { try? FileManager.default.removeItem(at: logURL) }
    if let handle = try? FileHandle(forWritingTo: logURL) {
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(line.utf8))
    } else {
        try? Data(line.utf8).write(to: logURL)
    }
}

func list(_ items: [String], limit: Int = 20) {
    items.prefix(limit).forEach { log("    \($0)") }
    if items.count > limit { log("    and \(items.count - limit) more") }
}

func alert(_ title: String, _ text: String) {
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = text
    alert.runModal()
}

func loadRules() -> Rules {
    let bundled = Bundle.main.url(forResource: "rules", withExtension: "json")
        ?? URL(fileURLWithPath: "Resources/rules.json")                       // `swift run` from the repo
    guard let defaults = try? Data(contentsOf: bundled), let builtIn = try? Rules.parse(defaults) else {
        fatalError("the app's own rules.json is missing or broken")
    }
    let file = RulesFile(folder: home.appendingPathComponent("Library/Application Support/bnet-mac-permfix"))
    do {
        let (rules, note) = try file.load(defaults: defaults)
        if let note { log(note) }
        return rules
    } catch {
        log("rules.json: \(error). Using the built-in rules")
        alert("Your rules.json has a problem", "\(error)\n\nThe built-in rules are used until it is fixed:\n\(file.url.path)")
        return builtIn
    }
}

if arguments.contains("--version") { print(version); exit(0) }
if let unknown = arguments.first(where: { !["--dry-run", "--fix-only"].contains($0) && $0.hasPrefix("--") }) {
    print("unknown option \(unknown). Options: --dry-run, --fix-only, --version"); exit(2)
}
let dryRun = arguments.contains("--dry-run")

guard let battleNet = NSWorkspace.shared.urlForApplication(withBundleIdentifier: battleNetID) else {
    alert("Battle.net isn't installed", "Install Battle.net first, then open this app again.")
    exit(1)
}

/// Opens Battle.net, or brings it to the front.
func openBattleNet() {
    let done = DispatchSemaphore(value: 0)
    var problem: Error?
    NSWorkspace.shared.openApplication(at: battleNet, configuration: .init()) { _, error in problem = error; done.signal() }
    _ = done.wait(timeout: .now() + 20)
    if let problem { log("could not open Battle.net: \(problem.localizedDescription)"); alert("Battle.net didn't open", problem.localizedDescription) }
}

// Battle.net checks permissions when it starts, so there is nothing to prevent if it's already open.
if arguments.isEmpty, !NSRunningApplication.runningApplications(withBundleIdentifier: battleNetID).isEmpty {
    log("Battle.net is already open")
    openBattleNet()
    exit(0)
}

log("bnet-mac-permfix \(version)")
let rules = loadRules()
let installs = FileManager.default.contents(atPath: Installs.database).map(Installs.parse) ?? []
let games = installs.filter { !["agent", "battle.net"].contains($0.product) }
if games.isEmpty { log("found no installed games") }

// Games can share a folder, as all versions of WoW do. Fix each folder once.
var fixers: [String: Fixer] = [:]
var covered: [String] = []
for game in games {
    guard let rule = rules.rule(for: game.product) else { log("no rule for \(game.product) in \(game.path), leaving it alone"); continue }
    guard let fixer = Fixer(root: game.path, rule: rule) else { log("\(game.path) isn't a game folder, leaving it alone"); continue }
    covered.append(game.product)
    fixers[game.path] = fixer
}

func fixAll(_ label: String, quiet: Bool = false) {
    for fixer in fixers.values {
        let report = fixer.run(dryRun: dryRun)
        if !quiet || !report.fixed.isEmpty { log("\(label) \(report.fixed.count) items in \(fixer.root)"); list(report.fixed) }
        if !quiet, !report.notOwned.isEmpty { log("\(report.notOwned.count) items belong to another user, can't fix them:"); list(report.notOwned) }
        if !quiet, !report.failed.isEmpty { log("\(report.failed.count) items failed:"); list(report.failed) }
    }
}

if dryRun || arguments.contains("--fix-only") { fixAll(dryRun ? "would fix" : "fixed"); exit(0) }

let before = ProgressWindow.show("Fixing file permissions…") {
    fixAll("fixed")
    return fixers.mapValues { $0.snapshot() }
}
let start = Date()
openBattleNet()
let updates = UpdatePrompt()
updates?.check()

// Other apps can rewrite files while Battle.net starts, so keep fixing until it has checked every game.
var finished: Date?
while Date().timeIntervalSince(start) < 60 {
    if finished == nil {
        fixAll("fixed while Battle.net was starting:", quiet: true)
        let agent = AgentLog(since: start)
        if !games.isEmpty, games.allSatisfy({ agent.checked($0.product) }) { finished = Date(); updates?.ask() }
    } else if Date().timeIntervalSince(finished!) > 12 { break }            // an update starts a few seconds after the check
    ProgressWindow.pause(0.5)
}
updates?.ask()                                                              // also if the check is never seen: an update may fix that
guard finished != nil else { log("result: unknown, Battle.net didn't check its games within a minute"); exit(0) }

var agent = AgentLog(since: start)
while Date().timeIntervalSince(start) < 1800, games.contains(where: { agent.updateStarted($0.product) && !agent.updateFinished($0.product) }) {
    ProgressWindow.pause(5)
    agent = AgentLog(since: start)
}
for game in games {
    let started = agent.updateStarted(game.product)
    if agent.failedPermissions(game.product) {
        log("result for \(game.product): FAILED the permissions check" + (covered.contains(game.product) ? "" : ", and has no rule"))
    } else {
        log("result for \(game.product): " + (started ? "updated, not because of permissions" : "no update"))
    }
}
for (root, old) in before where games.contains(where: { $0.path == root && agent.failedPermissions($0.product) }) {
    let changed = fixers[root]!.snapshot().filter { old[$0.key] != nil && old[$0.key] != $0.value }.sorted { $0.key < $1.key }
    log("Battle.net changed permissions on \(changed.count) items in \(root):")
    list(changed.map { "\($0.key) \(String(old[$0.key]!, radix: 8)) -> \(String($0.value, radix: 8))" }, limit: 50)
}
