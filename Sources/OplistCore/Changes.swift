import CryptoKit
import Foundation

public enum PRChange: Equatable, Sendable {
    case added
    case approvals(Int, Int)
    case requests(Int, Int)
    case changesRequested(Bool)
    case checks(CIStatus, CIStatus)
    case comments(Int, Int)
    case draft(Bool)
    case state(String, String)
}

/// Retain only the values needed to compare results. Sorting avoids flagging reordered reviews.
private struct ReviewSummary: Codable, Equatable {
    let count: Int
    let fingerprint: Data

    init(count: Int, identities: [String]) {
        self.count = count
        let value = identities.sorted().joined(separator: "\n")
        fingerprint = Data(SHA256.hash(data: Data(value.utf8)))
    }
}

private struct Baseline: Codable, Equatable {
    let added: Bool
    let approvals: ReviewSummary
    var requests: ReviewSummary?
    let changesRequested: Bool
    let checks: CIStatus
    var comments: Int?
    let draft: Bool
    let state: String

    init(_ pr: PullRequest, added: Bool = false) {
        self.added = added
        approvals = ReviewSummary(count: pr.approvals, identities: pr.approvers.map {
            ($0.login?.lowercased() ?? "") + "#" + ($0.url?.fragment ?? "")
        })
        requests = pr.reviewRequests.map { pending in
            ReviewSummary(count: pending.totalCount, identities: pending.reviewers.map {
                $0.name?.lowercased() ?? ""
            })
        }
        changesRequested = pr.changesRequested
        checks = pr.checks == .error ? .failed : pr.checks
        comments = pr.commentCount
        draft = pr.isDraft
        state = pr.state
    }

    mutating func compare(with current: Baseline) -> [PRChange] {
        var result: [PRChange] = added ? [.added] : []
        if approvals != current.approvals { result.append(.approvals(approvals.count, current.approvals.count)) }
        // A missing field is not a zero. Start comparing at the first known value.
        if requests == nil { requests = current.requests }
        if let requests, let next = current.requests, requests != next {
            result.append(.requests(requests.count, next.count))
        }
        if changesRequested != current.changesRequested { result.append(.changesRequested(current.changesRequested)) }
        if checks != current.checks { result.append(.checks(checks, current.checks)) }
        if comments == nil { comments = current.comments }
        if let comments, let next = current.comments, comments != next { result.append(.comments(comments, next)) }
        if draft != current.draft { result.append(.draft(current.draft)) }
        if state != current.state { result.append(.state(state, current.state)) }
        return result
    }
}

/// One history per saved query. Polling never acknowledges a change.
struct ChangeHistory {
    private var baselines: [String: Baseline]?
    private(set) var changes: [String: [PRChange]] = [:]
    private let defaults: UserDefaults
    private let key: String

    static func key(for id: UUID) -> String { "dashboard.changes.v1." + id.uuidString }

    init(for id: UUID, defaults: UserDefaults) {
        self.defaults = defaults
        key = Self.key(for: id)
        baselines = defaults.data(forKey: key).flatMap {
            try? PropertyListDecoder().decode([String: Baseline].self, from: $0)
        }
    }

    mutating func update(_ rows: [PullRequest]) {
        var retained = [String: Baseline]()
        changes.removeAll(keepingCapacity: true)
        for row in rows {
            if var baseline = baselines?[row.id] {
                let values = baseline.compare(with: Baseline(row))
                if !values.isEmpty { changes[row.id] = values }
                retained[row.id] = baseline
            } else {
                // A successful empty search is also a baseline.
                let added = baselines != nil
                retained[row.id] = Baseline(row, added: added)
                if added { changes[row.id] = [.added] }
            }
        }
        // Drop entries that no longer match, keeping storage bounded by the search limit.
        if baselines != retained {
            baselines = retained
            save()
        }
    }

    mutating func acknowledge(_ rows: [PullRequest]) {
        var changed = false
        for row in rows {
            guard changes.removeValue(forKey: row.id) != nil else { continue }
            baselines?[row.id] = Baseline(row)
            changed = true
        }
        if changed { save() }
    }

    private func save() {
        if let baselines, let data = try? PropertyListEncoder().encode(baselines) {
            defaults.set(data, forKey: key)
        }
    }
}
