import Foundation

/// What Battle.net's updater did since a moment in time, from its own logs.
public struct AgentLog {
    let lines: [Substring]

    public static let folder = "/Users/Shared/Battle.net/Agent"

    public init(text: String, since: String) {
        // [I 2026-12-28 00:55:33.0189] Message
        lines = text.split(separator: "\n").filter { $0.hasPrefix("[") && $0.dropFirst(3).prefix(19) >= since }
    }

    /// Reads the logs that changed since then. Their times are in UTC.
    public init(since: Date, folder: String = AgentLog.folder) {
        let fm = FileManager.default
        var text = ""
        for agent in (try? fm.contentsOfDirectory(atPath: folder)) ?? [] where agent.hasPrefix("Agent.") {
            let logs = "\(folder)/\(agent)/Logs"
            for name in (try? fm.contentsOfDirectory(atPath: logs)) ?? []
            where name.hasPrefix("Operations-") || name.hasPrefix("Agent-") {
                let path = "\(logs)/\(name)"
                guard let changed = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date, changed >= since,
                      let data = fm.contents(atPath: path) else { continue }
                text += String(decoding: data, as: UTF8.self) + "\n"
            }
        }
        self.init(text: text, since: Self.stamp(since))
    }

    static func stamp(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "UTC")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return format.string(from: date)
    }

    func has(_ text: String) -> Bool { lines.contains { $0.contains(text) } }

    public func checked(_ product: String) -> Bool { has("OP_VERSION for '\(product)' completed") }
    public func updateStarted(_ product: String) -> Bool { has("Reservation Created for \(product):OP_UPDATE") }
    public func updateFinished(_ product: String) -> Bool { has("Process finished OP_UPDATE for '\(product)'") }
    public func failedPermissions(_ product: String) -> Bool {
        has("Build marked non-playable for \(product): Permissions check failure")
    }
}
