import AppKit
import Carbon.HIToolbox
import SwiftUI
import OplistCore

@main @MainActor
final class OplistApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let desk = Desk()
    private let localMCP = LocalMCP()
    private var window: DeskWindow!

    static func main() {
        if CommandLine.arguments.dropFirst().first == "--mcp" {
            LocalMCP.serve()
            return
        }
        let app = NSApplication.shared
        let delegate = OplistApp()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = makeMenu()
        let frame = NSRect(x: 0, y: 0, width: 880, height: 640)
        window = DeskWindow(contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "Oplist"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.delegate = self
        window.desk = desk
        desk.window = window
        let hosting = NSHostingView(rootView: DashboardView(desk: desk))
        hosting.safeAreaRegions = []
        hosting.sizingOptions = []
        window.contentView = hosting
        window.minSize = NSSize(width: 360, height: 320)
        if !window.setFrameUsingName("OplistWindow") { window.center() }
        window.setFrameAutosaveName("OplistWindow")
        desk.setLevel()
        desk.hotkey.action = { [weak desk] in desk?.toggleVisibility() }
        desk.hotkey.install()
        localMCP.start(desk: desk)
        desk.show()
        desk.dashboard.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        desk.dashboard.stop()
        localMCP.stop()
        desk.hotkey.uninstall()
        window.saveFrame(usingName: "OplistWindow")
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        desk.show()
        return false
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if !desk.hasModal { desk.hide() }
        return false
    }

    @objc private func preferences() {
        guard !desk.hasModal else { return }
        desk.show()
        desk.showingSettings = true
    }
    @objc private func newPreset() {
        guard !desk.hasModal else { return }
        desk.show()
        desk.newPreset()
    }
    @objc private func editPreset() {
        guard !desk.hasModal else { return }
        desk.editing = desk.dashboard.selected
    }
    @objc private func refresh() { if !desk.hasModal { desk.dashboard.refresh() } }
    @objc private func find() { if !desk.hasModal { desk.beginFind() } }
    @objc private func toggleGrouping() { if !desk.hasModal { desk.toggleGrouping() } }
    @objc private func showWindow() { desk.show() }

    private func makeMenu() -> NSMenu {
        let bar = NSMenu()
        func group(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            item.submenu = NSMenu(title: title)
            bar.addItem(item)
            return item.submenu!
        }
        let app = group("Oplist")
        app.addItem(withTitle: "Oplist について", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "設定…", action: #selector(preferences), keyEquivalent: ",").target = self
        app.addItem(.separator())
        app.addItem(withTitle: "Oplist を隠す", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Oplist を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = group("プリセット")
        file.addItem(withTitle: "プリセットを追加…", action: #selector(newPreset), keyEquivalent: "n").target = self
        file.addItem(withTitle: "プリセットを編集…", action: #selector(editPreset), keyEquivalent: "e").target = self
        file.addItem(.separator())
        file.addItem(withTitle: "リポジトリ別の表示を切り替える", action: #selector(toggleGrouping), keyEquivalent: "g").target = self
        file.addItem(withTitle: "更新", action: #selector(refresh), keyEquivalent: "r").target = self
        let edit = group("編集")
        for (title, action, key) in [
            ("取り消す", "undo:", "z"), ("やり直す", "redo:", "Z"),
            ("カット", "cut:", "x"), ("コピー", "copy:", "c"), ("ペースト", "paste:", "v"),
            ("すべてを選択", "selectAll:", "a")
        ] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        edit.addItem(.separator())
        edit.addItem(withTitle: "一覧を絞り込む", action: #selector(find), keyEquivalent: "f").target = self
        let windowMenu = group("ウインドウ")
        windowMenu.addItem(withTitle: "一覧を表示", action: #selector(showWindow), keyEquivalent: "0").target = self
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "閉じる", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.windowsMenu = windowMenu
        return bar
    }
}

// Only handle list navigation in this window. Sheets use normal macOS editing shortcuts.
private final class DeskWindow: NSWindow {
    weak var desk: Desk?

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown, let desk, !desk.hasModal else { return super.sendEvent(event) }
        if desk.hotkey.handleKeyDown(event) { return }
        let modifiers = event.modifierFlags.intersection([.option, .command, .control, .shift])
        if modifiers == .command, let key = event.charactersIgnoringModifiers, let number = Int(key),
           (1...9).contains(number), number <= desk.dashboard.settings.presets.count {
            desk.choose(desk.dashboard.settings.presets[number - 1].id)
            return
        }
        guard modifiers.isEmpty, (firstResponder as? NSTextView)?.hasMarkedText() != true else {
            return super.sendEvent(event)
        }
        switch Int(event.keyCode) {
        case kVK_Escape:
            if desk.find { desk.endFind() } else { desk.hide() }
        case kVK_DownArrow: desk.move(1)
        case kVK_UpArrow: desk.move(-1)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if !event.isARepeat { desk.openSelected() }
        default: super.sendEvent(event)
        }
    }
}
