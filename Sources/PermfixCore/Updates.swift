import CryptoKit
import Foundation

public struct UpdateError: Error, CustomStringConvertible {
    public let description: String
    init(_ description: String) { self.description = description }
}

/// A newer version of this app on GitHub.
public struct Update: Equatable {
    public let version: String
    public let page: URL
    let file: URL
    let sha256: String
}

/// Finds newer versions in the app's GitHub releases, and swaps the app for them.
public struct Updater {
    public static let appName = "Bnet Permission Fix.app"
    static let maxSize = 64 << 20

    let api: URL       // describes the latest release
    let page: String   // where releases are, and the only place updates are downloaded from

    public init?(api: String, page: String) {
        guard let api = URL(string: api) else { return nil }
        self.api = api
        self.page = page
    }

    static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { $0.allSatisfy { ("0"..."9").contains($0) } ? Int($0) : nil }
        return parts.count == 3 && numbers.count == 3 ? numbers : nil
    }

    /// The release in GitHub's answer, or nil if it isn't newer than the current version.
    func parse(_ answer: Data, current: String) throws -> Update? {
        struct Release: Decodable {
            struct Asset: Decodable { let name: String; let browser_download_url: String; let digest: String? }
            let tag_name: String
            let assets: [Asset]
        }
        let release = try JSONDecoder().decode(Release.self, from: answer)
        let version = String(release.tag_name.dropFirst())
        guard release.tag_name.hasPrefix("v"), let new = Self.numbers(version) else { throw UpdateError("unexpected version \(release.tag_name)") }
        guard let old = Self.numbers(current), old.lexicographicallyPrecedes(new) else { return nil }
        let name = "bnet-mac-permfix-\(version).zip"
        guard let asset = release.assets.first(where: { $0.name == name }) else { throw UpdateError("version \(version) has no \(name)") }
        guard asset.browser_download_url == "\(page)/download/v\(version)/\(name)", let file = URL(string: asset.browser_download_url),
              let releasePage = URL(string: "\(page)/tag/v\(version)") else { throw UpdateError("the download isn't from this app's own page") }
        guard let digest = asset.digest, digest.hasPrefix("sha256:") else { throw UpdateError("GitHub gave no checksum for the download") }
        return Update(version: version, page: releasePage, file: file, sha256: String(digest.dropFirst(7)).lowercased())
    }

    static func check(_ download: Data, _ update: Update) throws {
        guard SHA256.hash(data: download).map({ String(format: "%02x", $0) }).joined() == update.sha256 else {
            throw UpdateError("the download doesn't match its checksum")
        }
    }

    public func latest(current: String) throws -> Update? {
        try parse(get(api, timeout: 10, current: current), current: current)
    }

    /// Replaces the app with the update. The app stays as it was if anything fails.
    public func install(_ update: Update, over app: URL, current: String) throws {
        let download = try get(update.file, timeout: 120, current: current)
        try Self.check(download, update)
        try Self.replace(app, with: download, version: update.version)
    }

    /// Whether the app can be replaced. macOS runs a new download from a read-only copy until it is moved.
    public static func canReplace(_ app: URL) -> Bool {
        app.pathExtension == "app" && !app.path.contains("/AppTranslocation/")
            && FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    /// Builds the whole new app next to the old one and swaps them, because macOS guards against changes inside an app.
    static func replace(_ app: URL, with zip: Data, version: String) throws {
        let files = FileManager.default
        let work = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: work) }
        let archive = work.appendingPathComponent("update.zip"), unpacked = work.appendingPathComponent("new")
        try zip.write(to: archive)
        _ = try run("/usr/bin/ditto", ["-x", "-k", archive.path, unpacked.path])

        let fresh = unpacked.appendingPathComponent(appName)
        let info = NSDictionary(contentsOf: fresh.appendingPathComponent("Contents/Info.plist"))
        guard let id = info?["CFBundleIdentifier"] as? String, id == "io.github.aseniah.bnet-mac-permfix" else { throw UpdateError("the download is another app") }
        // The signature is ad hoc: it shows the app is complete, not who built it.
        _ = try run("/usr/bin/codesign", ["--verify", "--strict", fresh.path])
        // One that can't run here must never replace one that can.
        let answer = try run(fresh.appendingPathComponent("Contents/MacOS/bnet-mac-permfix").path, ["--version"])
        guard answer == version else { throw UpdateError("the download is version \(answer), not \(version)") }

        let old = work.appendingPathComponent("old.app")
        try files.moveItem(at: app, to: old)
        do { try files.moveItem(at: fresh, to: app) } catch {
            try files.moveItem(at: old, to: app)
            throw error
        }
    }

    static func run(_ program: String, _ arguments: [String]) throws -> String {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: program)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let stop = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: stop)
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        process.waitUntilExit()
        stop.cancel()
        guard process.terminationStatus == 0 else { throw UpdateError("\((program as NSString).lastPathComponent) failed: \(text)") }
        return text
    }

    private func get(_ url: URL, timeout: TimeInterval, current: String) throws -> Data {
        let settings = URLSessionConfiguration.ephemeral
        settings.timeoutIntervalForResource = timeout
        var request = URLRequest(url: url)
        request.setValue("bnet-mac-permfix/\(current)", forHTTPHeaderField: "User-Agent")
        let done = DispatchSemaphore(value: 0)
        var result: Result<Data, Error> = .failure(UpdateError("no answer"))
        let session = URLSession(configuration: settings)
        session.dataTask(with: request) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if let error { result = .failure(error) }
            else if status != 200 { result = .failure(UpdateError("GitHub answered \(status)")) }
            else if let data, data.count <= Self.maxSize { result = .success(data) }
            else { result = .failure(UpdateError("the download is too large")) }
            done.signal()
        }.resume()
        done.wait()
        session.finishTasksAndInvalidate()
        return try result.get()
    }
}
