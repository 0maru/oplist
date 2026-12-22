import Testing
@testable import OplistCore

@Test("A held shortcut triggers once and can toggle again on the next press")
func repeatedPresses() {
    var press = ShortcutPress()
    let events = [false, true, true, true, false, false, true, false]
    let triggers = events.map { press.update(pressed: $0) }
    #expect(triggers == [false, true, false, false, false, false, true, false])
}

@Test("Hide a visible window even after focus changes, and restore it when out of view")
func shortcutWindowAction() {
    func toggle(visible: Bool = true, onActiveSpace: Bool = true, focused: Bool = false,
                exposed: Bool = true) -> WindowAction {
        WindowAction.toggle(visible: visible, onActiveSpace: onActiveSpace, focused: focused, exposed: exposed)
    }
    #expect(toggle(focused: true) == .hide)
    #expect(toggle(focused: false) == .hide)
    #expect(toggle(focused: true, exposed: false) == .hide)
    #expect(toggle(visible: false) == .show)
    #expect(toggle(onActiveSpace: false) == .show)
    #expect(toggle(exposed: false) == .show)
}
