import AppKit
import Observation
import OplistCore

@MainActor @Observable
final class Desk {
    let dashboard = Dashboard()
    let hotkey = ShortcutManager()
    var editing: Preset?
    var deleting: Preset?
    var showingSettings = false
    var showingLabelRules = false
    var find = false
    var filter = ""
    var changesOnly = false
    var focusRequest = 0
    var scrollRequest = 0
    var openError = false
    @ObservationIgnored weak var window: NSWindow?

    var listing: PRListing {
        let rows = dashboard.result?.items ?? []
        let changes = dashboard.changes
        return PRListing(changesOnly ? rows.filter { changes[$0.id] != nil } : rows,
                         filter: filter, groupByRepository: dashboard.settings.groupByRepository)
    }

    var items: [PullRequest] { listing.items }

    func toggleGrouping() { dashboard.setGrouping(!dashboard.settings.groupByRepository) }

    var selectedRow: String? {
        guard let id = dashboard.selected?.id else { return nil }
        return dashboard.recent[id]
    }

    var hasModal: Bool {
        editing != nil || deleting != nil || showingSettings || showingLabelRules || openError || window?.attachedSheet != nil
    }

    func choose(_ id: UUID) {
        guard id != dashboard.selected?.id else { return }
        endFind()
        dashboard.choose(id)
    }

    func newPreset() { editing = Preset(name: "", query: Preset.baseQuery) }

    func beginFind() {
        find = true
        focusRequest += 1
    }

    func endFind() {
        find = false
        filter = ""
    }

    func move(_ offset: Int) {
        guard let id = dashboard.selected?.id else { return }
        let list = items
        guard !list.isEmpty else { return }
        let current = list.firstIndex { $0.id == selectedRow }
        let anchor = dashboard.anchor(for: id)
        let first = list.firstIndex { $0.id == anchor } ?? 0
        let index = current.map { min(max(0, $0 + offset), list.count - 1) } ?? first
        dashboard.recent[id] = list[index].id
        scrollRequest += 1
    }

    func openSelected() {
        let list = items
        guard let id = dashboard.selected?.id, let row = list.first(where: { $0.id == selectedRow })
            ?? list.first(where: { $0.id == dashboard.anchor(for: id) }) ?? list.first else { return }
        open(row, in: id)
    }

    func open(_ row: PullRequest, in id: UUID) {
        guard NSWorkspace.shared.open(row.url) else {
            openError = true
            return
        }
        dashboard.recent[id] = row.id
        dashboard.markRead([row], in: id)
    }

    func setLevel() {
        window?.level = dashboard.settings.pinned ? .floating : .normal
    }

    func show() {
        guard let window else { return }
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        window.attachedSheet?.makeKey()
    }

    func hide() {
        // Ordering the window out also works when a different app has keyboard focus.
        if window?.attachedSheet == nil { window?.orderOut(nil) }
        NSApp.hide(nil)
    }

    var windowVisible: Bool {
        guard let window else { return false }
        return window.isVisible && !NSApp.isHidden && !window.isMiniaturized
    }

    func toggleVisibility() {
        guard let window else { return }
        let action = WindowAction.toggle(
            visible: windowVisible, onActiveSpace: window.isOnActiveSpace,
            focused: window.isKeyWindow || window.attachedSheet?.isKeyWindow == true,
            exposed: window.occlusionState.contains(.visible)
        )
        switch action {
        case .hide: hide()
        case .show: show()
        }
    }
}
