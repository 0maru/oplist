import Foundation

public struct Preset: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var query: String

    public init(id: UUID = UUID(), name: String, query: String) {
        self.id = id
        self.name = name
        self.query = query
    }

    public static let baseQuery = "is:pr author:@me state:open archived:false sort:created-desc"

    public static func defaults() -> [Preset] {
        [
            Preset(name: "自分のPR", query: baseQuery),
            Preset(name: "Draftを除く", query: baseQuery + " draft:false"),
            Preset(name: "CI失敗", query: baseQuery + " status:failure"),
            Preset(name: "承認済み", query: baseQuery + " review:approved"),
            Preset(name: "Draft", query: baseQuery + " draft:true")
        ] + reviewPresets()
    }

    static func reviewPresets() -> [Preset] {
        let open = "is:pr state:open archived:false"
        return [
            Preset(name: "レビュー依頼（自分宛て）", query: open + " user-review-requested:@me sort:updated-desc"),
            Preset(name: "レビュー依頼（チーム含む）", query: open + " review-requested:@me sort:updated-desc"),
            Preset(name: "変更依頼あり", query: baseQuery + " review:changes_requested")
        ]
    }
}

public enum RefreshInterval: Int, CaseIterable, Codable, Sendable {
    case off = 0, minute = 60, threeMinutes = 180, fiveMinutes = 300, quarterHour = 900

    public var label: String {
        self == .off ? "オフ" : "\(rawValue / 60)分ごと"
    }
}

public struct Preferences: Codable, Equatable, Sendable {
    private var addedReviewPresets = true
    public internal(set) var presets: [Preset]
    public internal(set) var selectedID: UUID?
    public internal(set) var interval: RefreshInterval = .minute
    public internal(set) var pinned = false
    public internal(set) var showsQuery = false
    public internal(set) var groupByRepository = false
    public internal(set) var labelRules: [LabelRule] = []
    public var selected: Preset? { presets.first { $0.id == selectedID } }

    public init(presets: [Preset] = Preset.defaults()) {
        self.presets = presets
        self.selectedID = presets.first?.id
    }

    public init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        presets = try data.decode([Preset].self, forKey: .presets)
        selectedID = try data.decodeIfPresent(UUID.self, forKey: .selectedID)
        interval = try data.decodeIfPresent(RefreshInterval.self, forKey: .interval) ?? .minute
        pinned = try data.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        showsQuery = try data.decodeIfPresent(Bool.self, forKey: .showsQuery) ?? false
        // Preserve presets and the selected search when opening pre-grouping settings.
        groupByRepository = try data.decodeIfPresent(Bool.self, forKey: .groupByRepository) ?? false
        labelRules = try data.decodeIfPresent([LabelRule].self, forKey: .labelRules) ?? []
        addedReviewPresets = try data.decodeIfPresent(Bool.self, forKey: .addedReviewPresets) ?? false
    }

    mutating func migratePresets() {
        guard !addedReviewPresets else { return }
        addedReviewPresets = true
        // These defaults contain only independent qualifiers. Keep existing names, order and IDs.
        func qualifiers(_ query: String) -> [Substring] {
            query.lowercased().split(whereSeparator: \.isWhitespace).sorted()
        }
        for candidate in Preset.reviewPresets() {
            let duplicate = presets.contains {
                $0.name.localizedCaseInsensitiveCompare(candidate.name) == .orderedSame ||
                qualifiers($0.query) == qualifiers(candidate.query)
            }
            if !duplicate { presets.append(candidate) }
        }
    }
}

public enum CIStatus: String, Codable, Sendable {
    case success = "SUCCESS", failed = "FAILURE", error = "ERROR"
    case pending = "PENDING", expected = "EXPECTED", none = "NONE", unknown = "UNKNOWN"
}

public struct PRLabel: Decodable, Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let color: String
}

public struct Approval: Equatable, Sendable {
    public let login: String?
    public let submittedAt: Date?
    public let url: URL?
}

public struct ReviewRequests: Equatable, Sendable {
    public struct Reviewer: Equatable, Sendable {
        public enum Kind: Sendable { case user, team, bot, unknown }
        public let name: String?
        public let kind: Kind
        public let previouslyApproved: Bool
    }

    public let reviewers: [Reviewer]
    public let totalCount: Int
}

public struct PullRequest: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let repository: String
    public let number: Int
    public let url: URL
    public let labels: [PRLabel]
    public let approvers: [Approval]
    public var approvals: Int { approvers.count }
    public let reviewRequests: ReviewRequests?
    public let commentCount: Int?
    public let ci: CIReport
    public var checks: CIStatus { ci.status }
    public var checksURL: URL { url.appendingPathComponent("checks") }
    public let createdAt: Date
    public let updatedAt: Date
    public let isDraft: Bool
    public let state: String
    public let changesRequested: Bool
}

/// Section order follows the first matching PR. Navigation uses the same row order as the view.
public final class PRListing: Sendable {
    public struct Group: Identifiable, Sendable {
        public let id: String
        public fileprivate(set) var items: [PullRequest]
    }

    public let items: [PullRequest]
    public let groups: [Group]
    private let positions: [String: Int]

    public init(_ results: [PullRequest], filter: String, groupByRepository: Bool) {
        let term = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = term.isEmpty ? results : results.filter { row in
            row.title.localizedCaseInsensitiveContains(term) ||
            row.repository.localizedCaseInsensitiveContains(term) ||
            "#\(row.number)".contains(term)
        }
        if groupByRepository {
            var sections = [Group]()
            var indices = [String: Int]()
            for row in matches {
                if let index = indices[row.repository] {
                    sections[index].items.append(row)
                } else {
                    indices[row.repository] = sections.count
                    sections.append(Group(id: row.repository, items: [row]))
                }
            }
            groups = sections
            items = sections.flatMap(\.items)
        } else {
            groups = []
            items = matches
        }
        positions = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($0.element.id, $0.offset) })
    }

    public func contains(_ id: String) -> Bool { positions[id] != nil }

    /// With no selection the first keystroke selects the visible anchor.
    public func target(selected: String?, offset: Int, anchor: @autoclosure () -> String?) -> PullRequest? {
        guard !items.isEmpty else { return nil }
        if let selected, let index = positions[selected] {
            return items[min(max(0, index + offset), items.count - 1)]
        }
        return items[anchor().flatMap { positions[$0] } ?? 0]
    }
}

public struct ResultPage: Sendable {
    public let items: [PullRequest]
    public let limited: Bool
    public let timestamp: Date

    public init(items: [PullRequest], limited: Bool = false, timestamp: Date = Date()) {
        self.items = items
        self.limited = limited
        self.timestamp = timestamp
    }
}

public protocol PRSearching: Sendable {
    func search(_ query: String) async throws -> ResultPage
}
