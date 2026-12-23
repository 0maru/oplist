import Foundation

public typealias JSONObject = [String: Any]

// One handler is shared by the stdio process and the app's local request receiver.
@MainActor
public enum MCP {
    private struct Tool {
        let name, description: String
        let parameters: [String]
        var optional: [String] = []
        var readOnly = false
        var destructive = false

        func accepts(_ args: JSONObject) -> Bool {
            let keys = Set(args.keys)
            return keys.isSuperset(of: parameters) && keys.isSubset(of: parameters + optional)
        }

        var schema: JSONObject {
            var fields: JSONObject = [:]
            for parameter in parameters + optional {
                if parameter == "seconds" {
                    fields[parameter] = ["type": "integer", "enum": RefreshInterval.allCases.map(\.rawValue)] as JSONObject
                } else if parameter == "position" {
                    fields[parameter] = ["type": "integer", "minimum": 1] as JSONObject
                } else if parameter == "color" {
                    fields[parameter] = ["type": "string", "enum": LabelRule.Color.allCases.map(\.rawValue)] as JSONObject
                } else if parameter == "enabled" || parameter == "highlight" {
                    fields[parameter] = ["type": "boolean"]
                } else {
                    fields[parameter] = ["type": "string", "minLength": 1] as JSONObject
                }
            }
            return [
                "name": name, "description": description,
                "inputSchema": ["type": "object", "properties": fields, "required": parameters, "additionalProperties": false] as JSONObject,
                "annotations": ["readOnlyHint": readOnly, "destructiveHint": destructive, "openWorldHint": false]
            ]
        }
    }

    private static let tools = [
        Tool(name: "list_presets", description: "List local Oplist preset IDs, names and GitHub queries.", parameters: [], readOnly: true),
        Tool(name: "add_preset", description: "Create a local preset and select it. Use GitHub search syntax.", parameters: ["name", "query"]),
        Tool(name: "edit_preset", description: "Replace a local preset's name and query, then select it.", parameters: ["id", "name", "query"]),
        Tool(name: "select_preset", description: "Switch the displayed preset by ID.", parameters: ["id"]),
        Tool(name: "delete_preset", description: "Delete a local preset by ID. Does not modify GitHub.", parameters: ["id"], destructive: true),
        Tool(name: "list_label_rules", description: "List local label decorations in priority order. The first enabled exact label match wins, ignoring case.",
             parameters: [], readOnly: true),
        Tool(name: "add_label_rule", description: "Append a display rule for a label across all presets. The badge text can be up to 40 characters. Color defaults to blue. Row highlight and enabled default to true.",
             parameters: ["label", "text"], optional: ["color", "highlight", "enabled"]),
        Tool(name: "edit_label_rule", description: "Update the supplied fields of a local label rule by ID. Set highlight to false for a badge only.",
             parameters: ["id"], optional: ["label", "text", "color", "highlight", "enabled"]),
        Tool(name: "move_label_rule", description: "Move a local rule to a position starting at 1 for highest priority.", parameters: ["id", "position"]),
        Tool(name: "delete_label_rule", description: "Remove a local display rule. Leaves GitHub labels intact.", parameters: ["id"], destructive: true),
        Tool(name: "get_settings", description: "Read Oplist settings, active preset and local refresh status, without PR details.", parameters: [], readOnly: true),
        Tool(name: "set_refresh_interval", description: "Set the polling interval in seconds. Zero disables polling.", parameters: ["seconds"]),
        Tool(name: "set_shortcut", description: "Set the global shortcut, for example Ctrl+Option+P, or off.", parameters: ["shortcut"]),
        Tool(name: "set_window_pinned", description: "Keep the Oplist window on top or return to normal.", parameters: ["enabled"]),
        Tool(name: "set_query_visible", description: "Show or hide the selected preset's query in the window.", parameters: ["enabled"]),
        Tool(name: "set_group_by_repository", description: "Group matching PRs under repository headers or show a flat list.", parameters: ["enabled"]),
        Tool(name: "refresh", description: "Refresh the current preset from GitHub.", parameters: [])
    ]

    public static func json(_ object: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("{}".utf8)
    }

    public static func failure(_ message: String) -> JSONObject {
        ["isError": true, "content": [["type": "text", "text": message]]]
    }

    public static func reply(_ line: Data, invoke: (JSONObject) -> JSONObject) -> Data? {
        var id: Any = NSNull()
        func error(_ code: Int, _ message: String) -> Data {
            json(["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message] as JSONObject] as JSONObject)
        }
        guard let object = try? JSONSerialization.jsonObject(with: line) else { return error(-32700, "Parse error") }
        guard let request = object as? JSONObject, request["jsonrpc"] as? String == "2.0",
              let method = request["method"] as? String else { return error(-32600, "Invalid Request") }
        guard let requestID = request["id"] else { return nil }
        guard requestID is String || requestID is Int else { return error(-32600, "Invalid id") }
        id = requestID
        let params = request["params"] as? JSONObject ?? [:]
        let result: JSONObject
        switch method {
        case "initialize":
            let supported = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
            let version = params["protocolVersion"] as? String ?? ""
            let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0-dev"
            result = ["protocolVersion": supported.contains(version) ? version : supported[0],
                      "capabilities": ["tools": ["listChanged": false]],
                      "serverInfo": ["name": "oplist", "version": appVersion]]
        case "ping": result = [:]
        case "tools/list": result = ["tools": tools.map(\.schema)]
        case "tools/call":
            guard let name = params["name"] as? String, tools.contains(where: { $0.name == name }) else {
                return error(-32602, "Unknown tool")
            }
            guard params["arguments"] == nil || params["arguments"] is JSONObject else {
                return error(-32602, "Invalid arguments")
            }
            result = invoke(["name": name, "arguments": params["arguments"] as? JSONObject ?? [:]])
        default: return error(-32601, "Method not found")
        }
        return json(["jsonrpc": "2.0", "id": id, "result": result] as JSONObject)
    }

    public static func execute(
        _ call: JSONObject, dashboard: Dashboard, shortcut: Shortcut, windowVisible: Bool,
        changeShortcut: (Shortcut) -> String?, busy: Bool = false
    ) -> JSONObject {
        guard let name = call["name"] as? String, let tool = tools.first(where: { $0.name == name }),
              let args = call["arguments"] as? JSONObject, tool.accepts(args) else {
            return failure("Invalid tool or arguments")
        }
        if busy && !tool.readOnly { return failure("Finish the open sheet in Oplist first.") }
        func success(_ value: JSONObject) -> JSONObject {
            let text = String(decoding: json(value), as: UTF8.self)
            return ["content": [["type": "text", "text": text]], "isError": false]
        }
        func row(_ preset: Preset) -> JSONObject {
            ["id": preset.id.uuidString, "name": preset.name, "query": preset.query, "selected": preset.id == dashboard.selected?.id]
        }
        func ruleRow(_ rule: LabelRule) -> JSONObject {
            ["id": rule.id.uuidString, "label": rule.label, "text": rule.text, "color": rule.color.rawValue,
             "highlight": rule.highlight, "enabled": rule.enabled]
        }
        func boolean(_ value: Any?) -> Bool? {
            guard let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
            return n.boolValue
        }
        let target = dashboard.settings.presets.first { $0.id.uuidString.lowercased() == (args["id"] as? String)?.lowercased() }
        let ruleID = (args["id"] as? String).flatMap(UUID.init(uuidString:))
        let currentRule = dashboard.settings.labelRules.first { $0.id == ruleID }
        switch name {
        case "list_presets": return success(["presets": dashboard.settings.presets.map(row)])
        case "list_label_rules": return success(["rules": dashboard.settings.labelRules.map(ruleRow)])
        case "add_label_rule", "edit_label_rule":
            if name == "edit_label_rule" {
                guard currentRule != nil else { return failure("Rule not found") }
                guard args.count > 1 else { return failure("Specify at least one change") }
            }
            var rule = currentRule ?? LabelRule()
            if let label = args["label"] {
                guard let label = label as? String else { return failure("Invalid label name") }
                rule.label = label
            }
            if let text = args["text"] {
                guard let text = text as? String else { return failure("Invalid badge text") }
                rule.text = text
            }
            if let color = args["color"] {
                guard let raw = color as? String, let value = LabelRule.Color(rawValue: raw) else { return failure("Invalid color") }
                rule.color = value
            }
            if let enabled = args["enabled"] {
                guard let value = boolean(enabled) else { return failure("Expected a boolean for enabled") }
                rule.enabled = value
            }
            if let highlight = args["highlight"] {
                guard let value = boolean(highlight) else { return failure("Expected a boolean for highlight") }
                rule.highlight = value
            }
            if let error = dashboard.settings.ruleError(rule) { return failure(error) }
            guard let saved = dashboard.saveRule(rule) else { return failure("Could not save label rule") }
            return success(ruleRow(saved))
        case "move_label_rule", "delete_label_rule":
            guard let rule = currentRule else { return failure("Rule not found") }
            if name == "delete_label_rule" {
                dashboard.deleteRule(rule.id)
            } else {
                guard boolean(args["position"]) == nil, let position = args["position"] as? Int,
                      position > 0, dashboard.moveRule(rule.id, to: position - 1) else { return failure("Invalid rule position") }
            }
            return success(["id": rule.id.uuidString])
        case "get_settings":
            let status = dashboard.loading ? "refreshing" : dashboard.error != nil ? "failed" :
                dashboard.result == nil ? "idle" : "success"
            return success(["selected": dashboard.selected?.id.uuidString as Any? ?? NSNull(),
                            "selected_name": dashboard.selected?.name as Any? ?? NSNull(),
                            "seconds": dashboard.settings.interval.rawValue, "shortcut": shortcut.rawValue,
                            "pinned": dashboard.settings.pinned, "show_query": dashboard.settings.showsQuery,
                            "group_by_repository": dashboard.settings.groupByRepository,
                            "label_rule_count": dashboard.settings.labelRules.count,
                            "window_visible": windowVisible,
                            "refresh_status": status,
                            "last_success_at": dashboard.result?.timestamp.ISO8601Format() as Any? ?? NSNull(),
                            "result_count": dashboard.result?.items.count as Any? ?? NSNull()])
        case "add_preset", "edit_preset":
            if name == "edit_preset" && target == nil { return failure("Preset not found") }
            guard let label = args["name"] as? String, let query = args["query"] as? String,
                  label.count <= 200, query.utf8.count <= 8192 else { return failure("Invalid name or query") }
            let preset = Preset(id: target?.id ?? UUID(), name: label, query: query)
            if let error = dashboard.validationError(preset) { return failure(error) }
            guard dashboard.save(preset), let saved = dashboard.selected else { return failure("Could not save preset") }
            return success(row(saved))
        case "delete_preset", "select_preset":
            guard let target else { return failure("Preset not found") }
            if name == "delete_preset" { dashboard.delete(target.id) } else { dashboard.choose(target.id) }
            return success(["id": target.id.uuidString])
        case "set_refresh_interval":
            guard let seconds = args["seconds"] as? NSNumber, CFGetTypeID(seconds) != CFBooleanGetTypeID(),
                  let number = seconds as? Int, let value = RefreshInterval(rawValue: number) else { return failure("Invalid interval") }
            dashboard.setInterval(value)
            return success(["seconds": number])
        case "set_shortcut":
            guard let text = args["shortcut"] as? String, let key = Shortcut(text) else { return failure("Invalid shortcut") }
            if let error = changeShortcut(key) { return failure(error) }
            return success(["shortcut": key.rawValue])
        case "set_window_pinned", "set_query_visible", "set_group_by_repository":
            guard let enabled = boolean(args["enabled"]) else { return failure("Expected a boolean") }
            if name == "set_group_by_repository" {
                dashboard.setGrouping(enabled)
            } else if name == "set_window_pinned" {
                if dashboard.settings.pinned != enabled { dashboard.togglePin() }
            } else if dashboard.settings.showsQuery != enabled { dashboard.toggleQuery() }
            return success(["enabled": enabled])
        case "refresh":
            guard dashboard.selected != nil else { return failure("No active preset") }
            dashboard.refresh()
            return success(["refreshing": dashboard.loading])
        default: return failure("Unknown tool")
        }
    }
}
