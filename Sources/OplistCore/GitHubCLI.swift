import Foundation

enum GitHubCLI {
    static func executable() throws -> URL {
        // Finder-launched apps don't inherit the user's interactive shell path.
        let locations = [
            "/opt/homebrew/bin/gh", "/usr/local/bin/gh",
            NSHomeDirectory() + "/.local/bin/gh", NSHomeDirectory() + "/.nix-profile/bin/gh",
            NSHomeDirectory() + "/.local/share/mise/shims/gh", "/run/current-system/sw/bin/gh"
        ]
        guard let path = locations.first(where: FileManager.default.isExecutableFile(atPath:)) else {
            throw GitHubFailure.noCLI
        }
        return URL(fileURLWithPath: path)
    }

    static func arguments(_ document: String, variables: [String: String]) -> [String] {
        var arguments = ["api", "graphql", "--hostname", "github.com", "-f", "query=" + document]
        for (key, value) in variables.sorted(by: { $0.key < $1.key }) {
            // Raw fields keep search syntax (including @me) out of shell and GraphQL code.
            arguments += ["-f", key + "=" + value]
        }
        return arguments
    }

    static func request(_ document: String, variables: [String: String]) async throws -> Data {
        try Task.checkCancellation()
        return try await run(executable(), arguments: arguments(document, variables: variables))
    }

    static func run(_ executable: URL, arguments: [String], timeout: Duration = .seconds(45)) async throws -> Data {
        let task = Process()
        task.executableURL = executable
        task.arguments = arguments
        task.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        task.environment = ProcessInfo.processInfo.environment.merging([
            "GH_HOST": "github.com", "GH_PROMPT_DISABLED": "1",
            "GH_PAGER": "cat", "GH_NO_UPDATE_NOTIFIER": "1", "NO_COLOR": "1"
        ]) { _, new in new }
        task.standardInput = FileHandle.nullDevice
        let output = Pipe()
        task.standardOutput = output
        task.standardError = output
        // Install completion before launch, even if the command exits immediately.
        let (exit, signal) = AsyncStream<Int32>.makeStream()
        task.terminationHandler = { process in
            signal.yield(process.terminationReason == .exit ? process.terminationStatus : -1)
            signal.finish()
        }
        return try await withTaskCancellationHandler {
            try await MainActor.run {
                try Task.checkCancellation()
                try task.run()
            }
            if Task.isCancelled, task.isRunning { task.terminate() }
            let watchdog = Task {
                do { try await Task.sleep(for: timeout) } catch { return }
                if task.isRunning { task.terminate() }
            }
            defer { watchdog.cancel() }
            // Drain the pipe while gh runs. Never block the main thread or wait on a different run loop.
            let data: Data = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(returning: output.fileHandleForReading.readDataToEndOfFile())
                }
            }
            var iterator = exit.makeAsyncIterator()
            let status = await iterator.next()
            try Task.checkCancellation()
            guard let status, status >= 0 else { throw GitHubFailure.timedOut }
            guard status == 0 else {
                let message = String(decoding: data, as: UTF8.self)
                let detail = message.split(separator: "\n").last(where: { $0.hasPrefix("gh:") })
                throw GitHubFailure.classify(detail.map(String.init) ?? message)
            }
            return data
        } onCancel: {
            if task.isRunning { task.terminate() }
        }
    }
}
