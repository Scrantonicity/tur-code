import AppKit

// A developer check with no screen, before anything else starts.
if ProcessInfo.processInfo.environment["TUR_CHECK"] != nil { exit(Snapshots.check() ? 0 : 1) }

// A developer check: what a launch here would find. It says so and leaves; nothing is brought forward.
if ProcessInfo.processInfo.environment["TUR_PRESENCE"] != nil {
    let others = Presence.others().map { "\($0.app.processIdentifier) \($0.tool ? "a tool run, not counted" : "a copy")" }
    print("tur processes beside this one: \(others.isEmpty ? "none" : others.joined(separator: "; "))")
    print("a launch now would find: " + (Presence.otherCopy().map { "another copy, pid \($0.processIdentifier)" } ?? "no other copy"))
    exit(0)
}

// One copy. A second one brings the first forward and leaves. The developer tools run beside the copy in use, and
// are never taken for a copy themselves.
if !Presence.isTool, let other = Presence.otherCopy() {
    NSLog("tur: another copy is running (pid %d). It comes forward, and this one leaves", other.processIdentifier)
    other.activate()
    exit(0)
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel?
    private var menuBar: MenuBar?

    func applicationDidFinishLaunching(_ notification: Notification) {
        Theme.registerFonts()
        NSApp.mainMenu = keysMenu()
        let model = AppModel()
        self.model = model
        menuBar = MenuBar(model: model)
        model.launch()
        // tur has no window of its own, so a launch by hand that shows nothing reads as "it did not open".
        // The card opens unless the Mac started tur at login, or another screen (first run, a receipt) is up.
        let atLogin = NSAppleEventManager.shared().currentAppleEvent?
            .paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        // Not in a snapshot run: opening the card reads the day again, over the made-up day the tool is drawing.
        if !atLogin, !model.config.lanes.isEmpty, model.receipt == nil, ProcessInfo.processInfo.environment["TUR_SNAPSHOT"] == nil {
            DispatchQueue.main.async { [weak self] in self?.openCard("launch") }
        } else {
            Trace.log("launch: no card (login=\(atLogin) lanes=\(model.config.lanes.count) receipt=\(model.receipt != nil))")
        }
    }

    private func openCard(_ why: String) {
        let bar = NSApp.windows.filter { $0.className.contains("StatusBar") }
            .map { "visible=\($0.isVisible) x=\(Int($0.frame.minX)) w=\(Int($0.frame.width))" }
        Trace.log("\(why): the card is asked for; active=\(NSApp.isActive) icon=\(bar)")
        menuBar?.open()                    // it waits for the icon's window when there is none yet, and says so in the trace
    }

    /// Opening tur again while it runs (Spotlight, Finder) shows the card.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Trace.log("reopen: visible windows=\(flag)")
        openCard("reopen")
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.quit()
    }

    /// Never shown (tur has no menu bar of its own). It gives ⌘Q, and ⌘X ⌘C ⌘V ⌘A in the fields.
    private func keysMenu() -> NSMenu {
        let app = NSMenu()
        app.addItem(withTitle: "לצאת מטור", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "עריכה")
        edit.addItem(withTitle: "גזירה", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "העתקה", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "הדבקה", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "בחירת הכול", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let main = NSMenu()
        for menu in [app, edit] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }
}

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.run()
