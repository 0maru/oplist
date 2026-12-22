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
    public internal(set) var presets: [Preset]
    public internal(set) var selectedID: UUID?
    public internal(set) var interval: RefreshInterval = .minute
    public internal(set) var pinned = false
    public internal(set) var showsQuery = false
    public var selected: Preset? { presets.first { $0.id == selectedID } }

    public init(presets: [Preset] = Preset.defaults()) {
        self.presets = presets
        self.selectedID = presets.first?.id
    }
}

public enum CIStatus: String, Sendable {
    case success = "SUCCESS", failed = "FAILURE", error = "ERROR"
    case pending = "PENDING", expected = "EXPECTED", none = "NONE", unknown = "UNKNOWN"
}

public struct PullRequest: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let repository: String
    public let number: Int
    public let url: URL
    public let approvals: Int
    public let checks: CIStatus
    public let createdAt: Date
    public let updatedAt: Date
    public let isDraft: Bool
    public let state: String
    public let changesRequested: Bool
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
