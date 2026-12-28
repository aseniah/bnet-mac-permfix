import AppKit

/// A small window with a spinner, shown while the app works.
enum ProgressWindow {
    /// Runs the work in the background with the window open, and returns once the window is gone.
    /// The work starts before the window is built, so the window doesn't hold it up.
    static func show<T>(_ text: String, during work: @escaping () -> T) -> T {
        var result: T?
        let app = NSApplication.shared
        var window: NSWindow?
        DispatchQueue.global(qos: .userInteractive).async {
            let value = work()
            DispatchQueue.main.async {                                    // runs once app.run() has started
                result = value
                window?.orderOut(nil)
                app.stop(nil)
                // stop() only takes effect after another event
                app.postEvent(NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                                 windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)!, atStart: true)
            }
        }
        app.setActivationPolicy(.accessory)
        window = make(text)
        window?.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        app.run()
        CATransaction.flush()                                             // the main thread may block next, with the window still on screen
        return result!
    }

    /// Waits like Thread.sleep, but still answers macOS, such as when it asks the app to quit at logout.
    static func pause(_ seconds: TimeInterval) {
        let end = Date().addingTimeInterval(seconds)
        while let event = NSApplication.shared.nextEvent(matching: .any, until: end, inMode: .default, dequeue: true) {
            NSApplication.shared.sendEvent(event)
        }
    }

    private static func make(_ text: String) -> NSWindow {
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.startAnimation(nil)
        let row = NSStackView(views: [spinner, NSTextField(labelWithString: text)])
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            row.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            row.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 32),
            row.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -32),
        ])

        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Bnet Permission Fix"
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none                                  // no fade, so it's gone at once
        window.contentView = content
        window.setContentSize(content.fittingSize)
        window.center()
        return window
    }
}
