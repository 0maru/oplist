import Carbon.HIToolbox
import Foundation

/// Carbon can repeat key-down events while a shortcut is held.
package struct ShortcutPress {
    package private(set) var held = false
    package init() {}

    package mutating func update(pressed: Bool) -> Bool {
        defer { held = pressed }
        return pressed && !held
    }
}

package enum WindowAction {
    case show, hide

    package static func toggle(visible: Bool, onActiveSpace: Bool, focused: Bool, exposed: Bool) -> Self {
        guard visible, onActiveSpace else { return .show }
        // A pinned window can remain exposed after the browser takes focus.
        return focused || exposed ? .hide : .show
    }
}

public struct Shortcut: Equatable, Sendable {
    public let code: UInt32
    public let modifiers: UInt32
    public static let off = Shortcut(code: 0, modifiers: 0, key: "")
    public static let standard = Shortcut(code: UInt32(kVK_ANSI_P), modifiers: UInt32(controlKey | optionKey), key: "P")
    private let key: String

    private init(code: UInt32, modifiers: UInt32, key: String) {
        self.code = code
        self.modifiers = modifiers
        self.key = key
    }

    private static let flags = [("⌃", controlKey), ("⌥", optionKey), ("⇧", shiftKey), ("⌘", cmdKey)]
    // Hardware positions are shared by Carbon and NSEvent. Store the key position, not typed text.
    private static let names: [Int: String] = [
        0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",10:"§",11:"B",
        12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",18:"1",19:"2",20:"3",21:"4",22:"6",
        23:"5",24:"=",25:"9",26:"7",27:"-",28:"8",29:"0",30:"]",31:"O",32:"U",33:"[",
        34:"I",35:"P",36:"Return",37:"L",38:"J",39:"'",40:"K",41:";",42:"\\",43:",",
        44:"/",45:"N",46:"M",47:".",48:"Tab",49:"Space",50:"\u{0060}",51:"Delete",
        64:"F17",65:"Num.",67:"Num*",69:"Num+",71:"Clear",75:"Num/",76:"Enter",
        78:"Num-",79:"F18",80:"F19",81:"Num=",82:"Num0",83:"Num1",84:"Num2",85:"Num3",
        86:"Num4",87:"Num5",88:"Num6",89:"Num7",90:"F20",91:"Num8",92:"Num9",93:"¥",
        94:"_",95:"Num,",96:"F5",97:"F6",98:"F7",99:"F3",100:"F8",101:"F9",
        103:"F11",105:"F13",106:"F16",107:"F14",109:"F10",111:"F12",113:"F15",
        115:"Home",116:"PageUp",117:"ForwardDelete",118:"F4",119:"End",120:"F2",
        121:"PageDown",122:"F1",123:"←",124:"→",125:"↓",126:"↑"
    ]

    public init?(code: UInt32, modifiers: UInt32) {
        guard let key = Self.names[Int(code)] else { return nil }
        let functionKey = key.hasPrefix("F") && Int(key.dropFirst()) != nil
        guard functionKey || modifiers & UInt32(controlKey | optionKey | cmdKey) != 0 else { return nil }
        self.init(code: code, modifiers: modifiers, key: key)
    }

    public init?(_ string: String) {
        if string == "オフ" || string.lowercased() == "off" { self = .off; return }
        var text = string.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        for (name, symbol) in [("CONTROL+", "⌃"), ("CTRL+", "⌃"), ("OPTION+", "⌥"), ("ALT+", "⌥"),
                               ("SHIFT+", "⇧"), ("COMMAND+", "⌘"), ("CMD+", "⌘")] {
            text = text.replacingOccurrences(of: name, with: symbol)
        }
        var modifiers: UInt32 = 0
        while let flag = Self.flags.first(where: { text.hasPrefix($0.0) }) {
            modifiers |= UInt32(flag.1)
            text.removeFirst()
        }
        guard let code = Self.names.first(where: { $0.value.uppercased() == text })?.key else { return nil }
        self.init(code: UInt32(code), modifiers: modifiers)
    }

    public var rawValue: String {
        if self == .off { return "オフ" }
        return Self.flags.filter { modifiers & UInt32($0.1) != 0 }.map(\.0).joined() + key
    }
}
