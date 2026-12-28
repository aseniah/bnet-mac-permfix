import Foundation

/// Adds missing permissions to a game's files. It never removes a permission, follows a link,
/// leaves the game's folder, or touches files that belong to someone else.
public struct Fixer {
    public let root: String
    public let rule: GameRule

    public struct Report {
        public var fixed: [String] = []
        public var notOwned: [String] = []
        public var failed: [String] = []
    }

    /// Nil unless Battle.net installed a game there, which it marks with a .product.db file.
    public init?(root: String, rule: GameRule) {
        var info = stat()
        guard root.hasPrefix("/"), lstat(root, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              lstat(root + "/.product.db", &info) == 0 else { return nil }
        self.root = root
        self.rule = rule
    }

    public func run(dryRun: Bool = false) -> Report {
        var report = Report()
        for path in rule.files.flatMap({ matches($0) }) { fix(path, dryRun, &report) }
        let folders = rule.folders.flatMap { matches($0) }.filter { kind($0) == S_IFDIR }
        walk(folders) { path, name in
            if rule.ignores(name) { return false }
            fix(path, dryRun, &report)
            return true
        }
        return report
    }

    /// Permissions of everything in the game's folder, to see what Battle.net changes.
    public func snapshot() -> [String: mode_t] {
        var modes: [String: mode_t] = [:]
        walk([root]) { path, _ in
            var info = stat()
            if lstat(path, &info) == 0, info.st_mode & S_IFMT != S_IFLNK { modes[path] = info.st_mode & 0o7777 }
            return true
        }
        return modes
    }

    func kind(_ path: String) -> mode_t {
        var info = stat()
        return lstat(path, &info) == 0 ? info.st_mode & S_IFMT : 0
    }

    /// Expands wildcards one folder at a time, without going through links.
    func matches(_ pattern: String) -> [String] {
        var found = [root]
        for part in pattern.split(separator: "/") {
            found = found.filter { kind($0) == S_IFDIR }.flatMap { folder in
                ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted()
                    .filter { glob(String(part), $0) }.map { folder + "/" + $0 }
            }
        }
        return found.filter { kind($0) != S_IFLNK }
    }

    func fix(_ path: String, _ dryRun: Bool, _ report: inout Report) {
        var info = stat()
        guard lstat(path, &info) == 0 else { return }
        let type = info.st_mode & S_IFMT, mode = info.st_mode & 0o7777
        guard type == S_IFREG || type == S_IFDIR, mode | rule.mode != mode else { return }
        guard info.st_uid == geteuid() else { report.notOwned.append(path); return }
        if dryRun || fchmodat(AT_FDCWD, path, mode | rule.mode, AT_SYMLINK_NOFOLLOW) == 0 { report.fixed.append(path) }
        else if errno != ENOENT { report.failed.append("\(path): \(String(cString: strerror(errno)))") }
    }

    /// Visits files and folders. Return false to skip one, with everything in it.
    func walk(_ folders: [String], visit: (_ path: String, _ name: String) -> Bool) {
        guard !folders.isEmpty else { return }
        var paths: [UnsafeMutablePointer<CChar>?] = folders.map { strdup($0) } + [nil]
        defer { paths.forEach { free($0) } }
        guard let tree = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return }
        defer { fts_close(tree) }
        while let entry = fts_read(tree) {
            if Int32(entry.pointee.fts_info) == FTS_DP { continue }
            let path = String(cString: entry.pointee.fts_path)
            if !visit(path, (path as NSString).lastPathComponent) { fts_set(tree, entry, FTS_SKIP) }
        }
    }
}
