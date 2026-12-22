import Foundation

public typealias JSONObject = [String: Any]

// One handler is shared by the stdio process and the app's local request receiver.
@MainActor
public enum MCP {
    private struct Tool {
        let name, description: String
        let parameters: [String]
        var readOnly = false
        var destructive = false

        var schema: JSONObject {
            var fields: JSONObject = [:]
            for parameter in parameters {
                if parameter == "seconds" {
                    fields[parameter] = ["type": "integer", "enum": RefreshInterval.allCases.map(\.rawValue)] as JSONObject
                } else if parameter == "enabled" {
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
            result = ["protocolVersion": supported.contains(version) ? version : supported[0],
                      "capabilities": ["tools": ["listChanged": false]],
                      "serverInfo": ["name": "oplist", "version": "0.3.0"]]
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
              let args = call["arguments"] as? JSONObject, Set(tool.parameters) == Set(args.keys) else {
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
        let target = dashboard.settings.presets.first { $0.id.uuidString.lowercased() == (args["id"] as? String)?.lowercased() }
        switch name {
        case "list_presets": return success(["presets": dashboard.settings.presets.map(row)])
        case "get_settings":
            let status = dashboard.loading ? "refreshing" : dashboard.error != nil ? "failed" :
                dashboard.result == nil ? "idle" : "success"
            return success(["selected": dashboard.selected?.id.uuidString as Any? ?? NSNull(),
                            "selected_name": dashboard.selected?.name as Any? ?? NSNull(),
                            "seconds": dashboard.settings.interval.rawValue, "shortcut": shortcut.rawValue,
                            "pinned": dashboard.settings.pinned, "show_query": dashboard.settings.showsQuery,
                            "group_by_repository": dashboard.settings.groupByRepository,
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
            guard let enabled = args["enabled"] as? NSNumber, CFGetTypeID(enabled) == CFBooleanGetTypeID() else {
                return failure("Expected a boolean")
            }
            if name == "set_group_by_repository" {
                dashboard.setGrouping(enabled.boolValue)
            } else if name == "set_window_pinned" {
                if dashboard.settings.pinned != enabled.boolValue { dashboard.togglePin() }
            } else if dashboard.settings.showsQuery != enabled.boolValue { dashboard.toggleQuery() }
            return success(["enabled": enabled.boolValue])
        case "refresh":
            guard dashboard.selected != nil else { return failure("No active preset") }
            dashboard.refresh()
            return success(["refreshing": dashboard.loading])
        default: return failure("Unknown tool")
        }
    }
}
