import AppKit
import PermfixCore

/// Looks for a new version of this app at most once a day, and asks before installing it.
final class UpdatePrompt {
    private let settings = UserDefaults.standard
    private let updater: Updater
    private let found = DispatchGroup()
    private var update: Update?
    private var asked = false

    /// Nil if checks are turned off or the app isn't a released build.
    init?() {
        guard settings.object(forKey: "checkForUpdates") == nil || settings.bool(forKey: "checkForUpdates"),
              let api = Bundle.main.object(forInfoDictionaryKey: "UpdateAPI") as? String,
              let page = Bundle.main.object(forInfoDictionaryKey: "UpdatePage") as? String,
              let updater = Updater(api: api, page: page) else { return nil }
        self.updater = updater
    }

    /// Checks in the background, so it never delays Battle.net.
    func check() {
        if let last = settings.object(forKey: "lastUpdateCheck") as? Date, (0..<86_400).contains(Date().timeIntervalSince(last)) { return }
        DispatchQueue.global().async(group: found) { [self] in
            do {
                update = try updater.latest(current: version)
                settings.set(Date(), forKey: "lastUpdateCheck")
                log("checked for updates: " + (update.map { "version \($0.version) is available" } ?? "this is the newest version"))
            } catch { log("couldn't check for updates: \(error)") }
        }
    }

    /// Asks about a new version, if there is one. Only the first call does anything.
    func ask() {
        if asked { return }
        asked = true
        guard found.wait(timeout: .now() + 11) == .success, let update, settings.string(forKey: "skippedVersion") != update.version else { return }
        let app = Bundle.main.bundleURL
        let canReplace = Updater.canReplace(app)
        let text = "You have version \(version)." + (canReplace ? ""
            : " It can't update itself from where it is. Download the new version, or move this one to your Applications folder first.")
        switch choose("Bnet Permission Fix \(update.version) is available", text, [canReplace ? "Update" : "Download", "Not Now", "Skip This Version"], whatsNew: update.page) {
        case 0 where canReplace: install(update, over: app)
        case 0: NSWorkspace.shared.open(update.page)
        case 1: log("not updating now, asking again in a day")
        case 2: settings.set(update.version, forKey: "skippedVersion"); log("skipping version \(update.version)")
        default: settings.removeObject(forKey: "lastUpdateCheck"); log("no answer about the update, asking next time")
        }
    }

    private func install(_ update: Update, over app: URL) {
        do {
            try updater.install(update, over: app, current: version)
            log("updated to \(update.version)")
            _ = choose("Updated to version \(update.version)", "It will be used the next time you open Bnet Permission Fix.", ["OK"])
        } catch {
            log("couldn't update to \(update.version): \(error)")
            settings.removeObject(forKey: "lastUpdateCheck")
            if choose("The update didn't work", "\(error)\n\nYou still have version \(version). You can download the new one yourself.", ["Download", "Cancel"]) == 0 {
                NSWorkspace.shared.open(update.page)
            }
        }
    }

    /// The number of the button clicked, or nil after two minutes. While a question is open,
    /// opening the app again does nothing, so it must not stay open forever.
    private func choose(_ title: String, _ text: String, _ buttons: [String], whatsNew: URL? = nil) -> Int? {
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        buttons.forEach { alert.addButton(withTitle: $0) }
        if let whatsNew {
            let link = NSTextField(labelWithAttributedString: NSAttributedString(string: "What's new", attributes: [.link: whatsNew, .font: NSFont.systemFont(ofSize: NSFont.systemFontSize)]))
            link.isSelectable = true                                          // links only work in selectable text
            link.allowsEditingTextAttributes = true
            link.sizeToFit()
            alert.accessoryView = link
        }
        let timer = Timer(timeInterval: 120, repeats: false) { _ in NSApplication.shared.abortModal() }
        RunLoop.main.add(timer, forMode: .modalPanel)
        defer { timer.invalidate(); alert.window.orderOut(nil) }
        let answer = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return buttons.indices.contains(answer) ? answer : nil
    }
}
