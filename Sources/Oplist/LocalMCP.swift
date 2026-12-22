import AppKit
import OplistCore

/// The client launches a stdio process. A per-launch Mach port routes validated tool
/// requests to the running GUI, the only owner of editable settings and hotkeys.
@MainActor
final class LocalMCP {
    private static let endpointKey = "mcp.session"
    private var port: CFMessagePort?
    private var source: CFRunLoopSource?
    private let name = "app.oplist.mac." + UUID().uuidString

    func start(desk: Desk) {
        var context = CFMessagePortContext(version: 0, info: Unmanaged.passUnretained(desk).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        port = CFMessagePortCreateLocal(nil, name as CFString, { _, _, data, pointer in
            guard let data, let pointer, CFDataGetLength(data) < 65536,
                  let call = try? JSONSerialization.jsonObject(with: data as Data) as? JSONObject else { return nil }
            let desk = Unmanaged<Desk>.fromOpaque(pointer).takeUnretainedValue()
            let response = MainActor.assumeIsolated {
                let result = MCP.execute(call, dashboard: desk.dashboard, shortcut: desk.hotkey.value,
                                         windowVisible: desk.windowVisible, changeShortcut: {
                    desk.hotkey.change($0)
                    return desk.hotkey.error
                }, busy: desk.hasModal)
                if result["isError"] as? Bool == false, let name = call["name"] as? String,
                   ["select_preset", "add_preset", "edit_preset", "delete_preset"].contains(name) {
                    desk.endFind()
                }
                return MCP.json(result)
            }
            return Unmanaged.passRetained(response as CFData)
        }, &context, nil)
        guard let port, let newSource = CFMessagePortCreateRunLoopSource(nil, port, 0) else { return }
        source = newSource
        CFRunLoopAddSource(CFRunLoopGetMain(), newSource, .commonModes)
        UserDefaults.standard.set(name, forKey: Self.endpointKey)
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port { CFMessagePortInvalidate(port) }
        if UserDefaults.standard.string(forKey: Self.endpointKey) == name {
            UserDefaults.standard.removeObject(forKey: Self.endpointKey)
        }
        port = nil
        source = nil
    }

    static func serve() {
        while let line = readLine() {
            autoreleasepool {
                guard var data = MCP.reply(Data(line.utf8), invoke: send) else { return }
                data.append(0x0a)
                FileHandle.standardOutput.write(data)
            }
        }
    }

    private static func send(_ call: JSONObject) -> JSONObject {
        guard let endpoint = UserDefaults.standard.string(forKey: endpointKey),
              let remote = CFMessagePortCreateRemote(nil, endpoint as CFString) else {
            return MCP.failure("Launch Oplist.app before using its tools.")
        }
        var reply: Unmanaged<CFData>?
        let status = CFMessagePortSendRequest(remote, 1, MCP.json(call) as CFData, 2, 4, CFRunLoopMode.defaultMode.rawValue, &reply)
        guard status == kCFMessagePortSuccess, let data = reply?.takeRetainedValue(),
              let result = try? JSONSerialization.jsonObject(with: data as Data) as? JSONObject else {
            return MCP.failure("Oplist did not respond. Check its current state before retrying.")
        }
        return result
    }

    static func copyConfiguration() {
        guard let path = Bundle.main.executableURL?.path else { return }
        let config: JSONObject = ["mcpServers": ["oplist": ["command": path, "args": ["--mcp"]] as JSONObject]]
        let text = String(decoding: MCP.json(config), as: UTF8.self)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
