import Foundation

public struct CIReport: Decodable, Equatable, Sendable {
    public let status: CIStatus
    public let checks: [CICheck]
    public let totalCount: Int

    init(status: CIStatus, checks: [CICheck] = [], totalCount: Int = 0) {
        self.status = status
        self.checks = checks.sorted { $0.phase.priority < $1.phase.priority }
        self.totalCount = max(totalCount, checks.count)
    }

    public init(from decoder: Decoder) throws {
        struct Rollup: Decodable {
            struct Contexts: Decodable {
                let nodes: [CheckNode?]?
                let totalCount: Int
            }
            let state: String
            let contexts: Contexts?
        }
        let rollup = try Rollup(from: decoder)
        // A partial page may omit the failing check. Always use GitHub's overall state.
        self.init(status: CIStatus(rawValue: rollup.state) ?? .unknown,
                  checks: rollup.contexts?.nodes?.compactMap { $0?.check } ?? [],
                  totalCount: rollup.contexts?.totalCount ?? 0)
    }
}

public struct CICheck: Identifiable, Equatable, Sendable {
    public enum Phase: String, Sendable {
        case failed = "FAILURE", error = "ERROR", timedOut = "TIMED_OUT", startupFailure = "STARTUP_FAILURE"
        case actionRequired = "ACTION_REQUIRED", running = "IN_PROGRESS", queued = "QUEUED"
        case pending = "PENDING", waiting = "WAITING", expected = "EXPECTED", requested = "REQUESTED"
        case cancelled = "CANCELLED", stale = "STALE", success = "SUCCESS", skipped = "SKIPPED"
        case neutral = "NEUTRAL", unknown = "UNKNOWN"

        fileprivate var priority: Int {
            switch self {
            case .failed, .error, .timedOut, .startupFailure, .actionRequired: 0
            case .running, .pending: 1
            case .queued, .waiting, .expected, .requested: 2
            case .cancelled, .stale, .unknown: 3
            case .success: 4
            case .skipped, .neutral: 5
            }
        }
    }

    public let id: String
    public let name: String
    public let workflow: String?
    public let phase: Phase
    public let summary: String?
    public let url: URL?

    public var hasJobLog: Bool {
        guard let url, url.host == "github.com" else { return false }
        return url.path.contains("/actions/runs/") && url.path.contains("/job/")
    }
}

private struct CheckNode: Decodable {
    struct Suite: Decodable {
        struct Run: Decodable {
            struct Workflow: Decodable { let name: String }
            let workflow: Workflow?
        }
        let workflowRun: Run?
    }
    let __typename: String
    let id, name, status, conclusion, title, detailsUrl, permalink: String?
    let checkSuite: Suite?
    let context, state, description, targetUrl: String?

    var check: CICheck? {
        guard let id else { return nil }
        let label: String, phase: String?, summary: String?, url: URL?
        switch __typename {
        case "CheckRun":
            guard let name else { return nil }
            label = name
            phase = conclusion ?? status
            summary = title
            url = link(detailsUrl) ?? link(permalink)
        case "StatusContext":
            guard let context else { return nil }
            label = context
            phase = state
            summary = description
            url = link(targetUrl)
        default:
            return nil
        }
        let note = summary?.trimmingCharacters(in: .whitespacesAndNewlines)
        return CICheck(id: id, name: label, workflow: checkSuite?.workflowRun?.workflow?.name,
                       phase: CICheck.Phase(rawValue: phase ?? "") ?? .unknown,
                       summary: note == label || note == "" ? nil : note, url: url)
    }

    private func link(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value), url.scheme == "https",
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
        return url
    }
}
