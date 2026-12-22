import AppKit
import Carbon.HIToolbox
import Observation
import OplistCore

@MainActor @Observable
final class ShortcutManager {
    private(set) var value: Shortcut = .off
    private(set) var error: String?
    private(set) var recording = false
    private(set) var hint: String?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var registration: EventHotKeyRef?
    @ObservationIgnored private var handler: EventHandlerRef?
    @ObservationIgnored var action: (() -> Void)?

    func install() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard status == noErr, key.signature == 0x4F504C53 else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<ShortcutManager>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                if manager.recording { manager.stopRecording() } else { manager.action?() }
            }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard result == noErr else {
            error = "ショートカットを初期化できませんでした。"
            return
        }
        let stored = UserDefaults.standard.string(forKey: "hotkey")
        change(stored.flatMap(Shortcut.init) ?? .standard)
    }

    // This monitor exists only while the settings sheet is recording a single key combination.
    func record() {
        if recording { stopRecording(); return }
        recording = true
        hint = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording, event.window?.isSheet == true else { return event }
            if !event.isARepeat { self.capture(event) }
            return nil
        }
    }

    private func capture(_ event: NSEvent) {
        if Int(event.keyCode) == kVK_Escape { stopRecording(); return }
        var flags: UInt32 = 0
        if event.modifierFlags.contains(.command) { flags |= UInt32(cmdKey) }
        if event.modifierFlags.contains(.control) { flags |= UInt32(controlKey) }
        if event.modifierFlags.contains(.option) { flags |= UInt32(optionKey) }
        if event.modifierFlags.contains(.shift) { flags |= UInt32(shiftKey) }
        if Int(event.keyCode) == kVK_Delete && flags == 0 { change(.off); return }
        guard let candidate = Shortcut(code: UInt32(event.keyCode), modifiers: flags) else {
            hint = "⌘、⌃、⌥ のどれかを押しながらキーを入力してください。"
            return
        }
        change(candidate)
    }

    func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        hint = nil
    }

    func change(_ choice: Shortcut) {
        stopRecording()
        error = nil
        var newKey: EventHotKeyRef?
        if value != choice {
            if choice != .off {
                let keyID = EventHotKeyID(signature: 0x4F504C53, id: choice.modifiers + choice.code)
                let status = RegisterEventHotKey(choice.code, choice.modifiers, keyID,
                                                GetApplicationEventTarget(), 0, &newKey)
                guard status == noErr else {
                    error = "\(choice.rawValue) は使えません。ほかのキーを選んでください。"
                    return
                }
            }
            if let registration { UnregisterEventHotKey(registration) }
            registration = newKey
            value = choice
        }
        UserDefaults.standard.set(choice.rawValue, forKey: "hotkey")
    }

    func uninstall() {
        stopRecording()
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
        handler = nil
        registration = nil
    }
}
