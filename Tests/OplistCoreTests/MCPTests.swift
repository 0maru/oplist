import Foundation
import Testing
@testable import OplistCore

@Test("Shortcut key combinations can be recorded and restored without a preset list")
func recording() {
    #expect(Shortcut("Ctrl+Option+P") == Shortcut.standard)
    #expect(Shortcut("Control+Shift+Alt+K")?.rawValue == "⌃⌥⇧K")
    #expect(Shortcut("Cmd+Alt+Space")?.rawValue == "⌥⌘Space")
    #expect(Shortcut("off") == Shortcut.off)
    #expect(Shortcut("F13")?.rawValue == "F13")
    #expect(Shortcut("shift+p") == nil)
    #expect(Shortcut("cmd") == nil)
    for code in 0...126 {
        if let shortcut = Shortcut(code: UInt32(code), modifiers: Shortcut.standard.modifiers) {
            #expect(Shortcut(shortcut.rawValue) == shortcut)
        }
    }
}

@Test("MCP negotiates stdio, ignores notifications and rejects unknown commands")
@MainActor func protocolRoundTrip() throws {
    func send(_ message: String) throws -> JSONObject? {
        guard let response = MCP.reply(Data(message.utf8), invoke: { _ in
            Issue.record("Unexpected invocation")
            return [:]
        }) else { return nil }
        return try JSONSerialization.jsonObject(with: response) as? JSONObject
    }
    let handshake = try send(#"{"jsonrpc":"2.0","method":"initialize","params":{"protocolVersion":"2025-06-18"},"id":"a"}"#)
    #expect(handshake?["id"] as? String == "a")
    #expect((handshake?["result"] as? JSONObject)?["protocolVersion"] as? String == "2025-06-18")
    let notification = try send(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
    #expect(notification == nil)
    let listing = try send(#"{"jsonrpc":"2.0","method":"tools/list","id":2}"#)
    let entries = try #require((listing?["result"] as? JSONObject)?["tools"] as? [JSONObject])
    #expect(entries.contains { $0["name"] as? String == "set_group_by_repository" })
    let addRule = try #require(entries.first { $0["name"] as? String == "add_label_rule" })
    let schema = try #require(addRule["inputSchema"] as? JSONObject)
    #expect(schema["required"] as? [String] == ["label", "text"])
    #expect((schema["properties"] as? JSONObject)?["highlight"] != nil)
    let invalid = try send(#"{"jsonrpc":"2.0","method":"tools/call","params":{"name":"unknown"},"id":5}"#)
    #expect((invalid?["error"] as? JSONObject)?["code"] as? Int == -32602)
}

@Test("MCP changes the same settings as the window and protects active edits")
@MainActor func localActions() throws {
    let domain = "OplistTests-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let model = Dashboard(defaults: defaults)
    var hotkey = Shortcut.standard
    @discardableResult
    func call(_ name: String, _ args: JSONObject = [:], busy: Bool = false, fails: Bool = false) throws -> JSONObject {
        let request = MCP.json(["jsonrpc": "2.0", "method": "tools/call", "id": 1,
                                "params": ["name": name, "arguments": args] as JSONObject] as JSONObject)
        let data = MCP.reply(request) { call in
            MCP.execute(call, dashboard: model, shortcut: hotkey, windowVisible: true,
                        changeShortcut: { hotkey = $0; return nil }, busy: busy)
        }
        let reply = try #require(JSONSerialization.jsonObject(with: data ?? Data()) as? JSONObject)
        let result = try #require(reply["result"] as? JSONObject)
        #expect(result["isError"] as? Bool == fails)
        if fails { return [:] }
        let content = try #require(result["content"] as? [JSONObject])
        let text = try #require(content.first?["text"] as? String)
        return try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? JSONObject)
    }
    let initial = try #require(model.selected)
    let added = try call("add_preset", ["name":"Example","query":"is:pr draft:true"])
    let id = try #require(added["id"] as? String)
    #expect(model.selected?.id.uuidString == id)
    try call("edit_preset", ["id":id,"name":"Changed","query":"is:pr is:open"])
    #expect(model.selected?.name == "Changed")
    try call("delete_preset", ["id":id], busy: true, fails: true)
    #expect(model.settings.presets.count == Preset.defaults().count + 1)
    try call("select_preset", ["id":initial.id.uuidString])
    #expect(model.selected == initial)
    try call("delete_preset", ["id":id])
    let list = try call("list_presets")
    #expect((list["presets"] as? [JSONObject])?.count == Preset.defaults().count)
    try call("set_refresh_interval", ["seconds":180])
    try call("set_refresh_interval", ["seconds":15], fails: true)
    try call("set_refresh_interval", ["seconds":false], fails: true)
    try call("set_shortcut", ["shortcut":"Control+Option+M"])
    try call("set_window_pinned", ["enabled":true])
    try call("set_window_pinned", ["enabled":0], fails: true)
    try call("set_query_visible", ["enabled":true])
    try call("set_group_by_repository", ["enabled":true])
    try call("set_group_by_repository", ["enabled":true])
    try call("set_group_by_repository", ["enabled":"false"], fails: true)
    let first = try call("add_label_rule", ["label":"bug", "text":"Fix", "color":"red"])
    let firstID = try #require(first["id"] as? String)
    #expect(first["enabled"] as? Bool == true)
    try call("add_label_rule", ["label":"bug","text":"Duplicate"], fails: true)
    try call("add_label_rule", ["label":"docs","text":"Read","color":"unknown"], fails: true)
    try call("add_label_rule", ["label":"docs","text":"Read","other":false], fails: true)
    try call("add_label_rule", ["label":"docs","text":"Read","highlight":1], fails: true)
    let second = try call("add_label_rule", ["label":"docs","text":"Read","highlight":false])
    let secondID = try #require(second["id"] as? String)
    try call("move_label_rule", ["id":secondID,"position":0], fails: true)
    try call("move_label_rule", ["id":secondID,"position":true], fails: true)
    try call("move_label_rule", ["id":secondID,"position":1])
    try call("edit_label_rule", ["id":secondID,"label":"BUG"], fails: true)
    try call("edit_label_rule", ["id":secondID,"enabled":false], busy:true, fails: true)
    let edited = try call("edit_label_rule", ["id":secondID,"text":"Docs","enabled":false])
    #expect(edited["enabled"] as? Bool == false)
    #expect(edited["highlight"] as? Bool == false)
    #expect(edited["label"] as? String == "docs")
    let rules = try call("list_label_rules", busy:true)
    #expect((rules["rules"] as? [JSONObject])?.compactMap { $0["id"] as? String } == [secondID, firstID])
    try call("delete_label_rule", ["id":secondID])
    try call("edit_label_rule", ["id":secondID,"color":"red"], fails: true)
    let state = try call("get_settings")
    #expect(state["label_rule_count"] as? Int == 1)
    #expect(state["shortcut"] as? String == "⌃⌥M")
    #expect(state["seconds"] as? Int == 180)
    #expect(state["pinned"] as? Bool == true)
    #expect(state["show_query"] as? Bool == true)
    #expect(state["group_by_repository"] as? Bool == true)
    #expect(state["window_visible"] as? Bool == true)
    #expect(state["refresh_status"] as? String == "idle")
    #expect(Dashboard(defaults: defaults).settings == model.settings)
}
