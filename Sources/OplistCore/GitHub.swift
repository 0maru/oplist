import Foundation

enum GitHubFailure: LocalizedError, Sendable {
    case noCLI, signIn, timedOut, network, limit, invalidData, query(String)

    var errorDescription: String? {
        switch self {
        case .noCLI: "GitHub CLI（gh）が見つかりません。GitHub CLI をインストールしてください。"
        case .signIn: "GitHub に接続するには、GitHub CLI で github.com にログインしてください。"
        case .timedOut: "GitHub の応答がありません。時間をおいて再試行してください。"
        case .network: "GitHub に接続できません。ネットワークを確認してください。"
        case .limit: "GitHub API の利用上限に達しました。時間をおいて再試行してください。"
        case .invalidData: "GitHub の応答を読み取れませんでした。もう一度更新してください。"
        case .query(let message): "GitHub 検索エラー　" + message
        }
    }

    static func classify(_ message: String) -> Self {
        let lower = message.lowercased()
        if ["auth login", "authentication", "bad credentials", "http 401", "not logged in"].contains(where: lower.contains) {
            return .signIn
        }
        if lower.contains("rate limit") || lower.contains("rate_limit") { return .limit }
        if lower.contains("timeout") || lower.contains("timed out") { return .timedOut }
        if ["error connecting", "network", "no such host", "connection refused"].contains(where: lower.contains) {
            return .network
        }
        return .query(String(message.trimmingCharacters(in: .whitespacesAndNewlines).prefix(260)))
    }
}

public struct GitHub: PRSearching {
    typealias Request = @Sendable (_ document: String, _ variables: [String: String]) async throws -> Data
    private let request: Request

    public init() { self.request = GitHubCLI.request }
    init(request: @escaping Request) { self.request = request }

    static let searchDocument = """
        query Oplist($q: String!, $cursor: String) {
          search(query: $q, type: ISSUE, first: 100, after: $cursor) {
            issueCount
            pageInfo { hasNextPage endCursor }
            nodes {
              __typename
              ... on PullRequest {
                id number title url state isDraft createdAt updatedAt reviewDecision totalCommentsCount
                repository { nameWithOwner }
                labels(first: 100) {
                  nodes { id name color }
                  pageInfo { hasNextPage endCursor }
                }
                latestOpinionatedReviews(first: 100) {
                  nodes { state author { login } submittedAt url }
                  pageInfo { hasNextPage endCursor }
                }
                reviewRequests(first: 100) {
                  totalCount
                  nodes {
                    requestedReviewer {
                      __typename
                      ... on Actor { login }
                      ... on Team { combinedSlug }
                      ... on EnterpriseTeam { slug }
                    }
                  }
                }
                statusCheckRollup {
                  state
                  contexts(first: 100) {
                    totalCount
                    nodes {
                      __typename
                      ... on CheckRun {
                        id name status conclusion title detailsUrl permalink
                        checkSuite { workflowRun { workflow { name } } }
                      }
                      ... on StatusContext { id context state description targetUrl }
                    }
                  }
                }
              }
            }
          }
        }
        """

    private static let moreLabels = """
        query OplistLabels($id: ID!, $cursor: String!) {
          node(id: $id) {
            ... on PullRequest {
              labels(first: 100, after: $cursor) {
                nodes { id name color }
                pageInfo { hasNextPage endCursor }
              }
            }
          }
        }
        """

    private static let moreReviews = """
        query OplistReviews($id: ID!, $cursor: String!) {
          node(id: $id) {
            ... on PullRequest {
              latestOpinionatedReviews(first: 100, after: $cursor) {
                nodes { state author { login } submittedAt url }
                pageInfo { hasNextPage endCursor }
              }
            }
          }
        }
        """

    public func search(_ query: String) async throws -> ResultPage {
        var variables = ["q": query]
        var items = [PullRequest]()
        var seen = Set<String>()
        var cursors = Set<String>()
        for page in 1...10 {
            try Task.checkCancellation()
            let data = try await request(Self.searchDocument, variables)
            guard let result = try Self.decode(data).search else { throw GitHubFailure.invalidData }
            for case let .pull(node) in result.nodes.compactMap({ $0 }) where seen.insert(node.id).inserted {
                try Task.checkCancellation()
                items.append(try await convert(node))
            }
            if page == 10 || !result.pageInfo.hasNextPage {
                let limited = result.pageInfo.hasNextPage || result.issueCount > 1000
                return ResultPage(items: items, limited: limited)
            }
            guard let cursor = result.pageInfo.endCursor, cursors.insert(cursor).inserted else {
                throw GitHubFailure.invalidData
            }
            variables["cursor"] = cursor
        }
        throw GitHubFailure.invalidData
    }

    private func labels(for node: PRNode) async throws -> [PRLabel] {
        guard var page = node.labels else { return [] }
        var labels = [PRLabel]()
        var seen = Set<String>()
        var cursors = Set<String>()
        while true {
            for case let label? in page.nodes where seen.insert(label.id).inserted {
                labels.append(label)
            }
            guard page.pageInfo.hasNextPage else { return labels }
            try Task.checkCancellation()
            guard let cursor = page.pageInfo.endCursor, cursors.insert(cursor).inserted else {
                throw GitHubFailure.invalidData
            }
            let data = try await request(Self.moreLabels, ["id": node.id, "cursor": cursor])
            guard let next = try Self.decode(data).node?.labels else { throw GitHubFailure.invalidData }
            page = next
        }
    }

    private func convert(_ node: PRNode) async throws -> PullRequest {
        guard node.url.scheme == "https", node.url.host == "github.com", node.url.user == nil,
              node.url.path == "/\(node.repository.nameWithOwner)/pull/\(node.number)" else {
            throw GitHubFailure.invalidData
        }
        // The API returns the latest decisive review for each reviewer, not every review event.
        var reviews = node.latestOpinionatedReviews
        var approvers = reviews.approvals(for: node.url)
        var cursors = Set<String>()
        while reviews.pageInfo.hasNextPage {
            try Task.checkCancellation()
            guard let cursor = reviews.pageInfo.endCursor, cursors.insert(cursor).inserted else {
                throw GitHubFailure.invalidData
            }
            let data = try await request(Self.moreReviews, ["id": node.id, "cursor": cursor])
            guard let next = try Self.decode(data).node?.latestOpinionatedReviews else {
                throw GitHubFailure.invalidData
            }
            reviews = next
            approvers += next.approvals(for: node.url)
        }
        return PullRequest(
            id: node.id, title: node.title, repository: node.repository.nameWithOwner,
            number: node.number, url: node.url, labels: try await labels(for: node), approvers: approvers,
            reviewRequests: node.reviewRequests?.pending(approvers: approvers),
            commentCount: node.totalCommentsCount,
            ci: node.statusCheckRollup ?? CIReport(status: .none),
            createdAt: node.createdAt, updatedAt: node.updatedAt,
            isDraft: node.isDraft, state: node.state, changesRequested: node.reviewDecision == "CHANGES_REQUESTED"
        )
    }

    private static func decode(_ data: Data) throws -> Payload {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let reply: Envelope
        do {
            reply = try decoder.decode(Envelope.self, from: data)
        } catch { throw GitHubFailure.invalidData }
        if let problem = reply.errors?.first { throw GitHubFailure.classify(problem.message) }
        guard let payload = reply.data else { throw GitHubFailure.invalidData }
        return payload
    }
}

private struct Envelope: Decodable {
    struct Failure: Decodable { let message: String }
    let errors: [Failure]?
    let data: Payload?
}

private struct Payload: Decodable {
    struct Search: Decodable {
        let nodes: [SearchNode?]
        let pageInfo: PageInfo
        let issueCount: Int
    }
    struct More: Decodable {
        let latestOpinionatedReviews: Reviews?
        let labels: Labels?
    }
    let search: Search?
    let node: More?
}

private struct PageInfo: Decodable {
    let hasNextPage: Bool
    let endCursor: String?
}

private enum SearchNode: Decodable {
    case pull(PRNode), other
    private enum Keys: String, CodingKey { case __typename }
    init(from decoder: Decoder) throws {
        let type = try decoder.container(keyedBy: Keys.self).decode(String.self, forKey: .__typename)
        self = type == "PullRequest" ? .pull(try PRNode(from: decoder)) : .other
    }
}

private struct Reviews: Decodable {
    struct Entry: Decodable {
        struct Author: Decodable { let login: String }
        let state: String
        let author: Author?
        let submittedAt: Date?
        let url: String?
    }
    let nodes: [Entry?]
    let pageInfo: PageInfo

    func approvals(for pullRequest: URL) -> [Approval] {
        nodes.compactMap { entry in
            guard let entry, entry.state == "APPROVED" else { return nil }
            let login = entry.author?.login.trimmingCharacters(in: .whitespacesAndNewlines)
            let url = entry.url.flatMap { value in
                value.hasPrefix(pullRequest.absoluteString + "#pullrequestreview-") ? URL(string: value) : nil
            }
            // A deleted account can still have an approval on the PR.
            return Approval(login: login == "" ? nil : login, submittedAt: entry.submittedAt, url: url)
        }
    }
}

private struct Requests: Decodable {
    struct Request: Decodable {
        struct Target: Decodable {
            let __typename: String
            let login, combinedSlug, slug: String?
        }
        let requestedReviewer: Target?
    }
    let nodes: [Request?]?
    let totalCount: Int

    func pending(approvers: [Approval]) -> ReviewRequests {
        // A new request can coexist with a previous approval from the same account.
        let approved = Set(approvers.compactMap { $0.login?.lowercased() })
        let reviewers = (nodes ?? []).map { request -> ReviewRequests.Reviewer in
            let target = request?.requestedReviewer
            let kind: ReviewRequests.Reviewer.Kind
            switch target?.__typename {
            case "Team", "EnterpriseTeam": kind = .team
            case "User", "Mannequin": kind = .user
            case "Bot": kind = .bot
            default: kind = .unknown
            }
            let name = (target?.login ?? target?.combinedSlug ?? target?.slug)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let repeated = target?.login.map { approved.contains($0.lowercased()) } ?? false
            return .init(name: name == "" ? nil : name, kind: kind, previouslyApproved: repeated)
        }
        return ReviewRequests(reviewers: reviewers, totalCount: max(totalCount, reviewers.count))
    }
}

private struct Labels: Decodable {
    let nodes: [PRLabel?]
    let pageInfo: PageInfo
}

private struct PRNode: Decodable {
    struct Repo: Decodable { let nameWithOwner: String }
    let id, title, state: String
    let number: Int
    let url: URL
    let repository: Repo
    let createdAt, updatedAt: Date
    let isDraft: Bool
    let reviewDecision: String?
    let totalCommentsCount: Int?
    let labels: Labels?
    let latestOpinionatedReviews: Reviews
    let reviewRequests: Requests?
    let statusCheckRollup: CIReport?
}
