import Testing
import Foundation
@testable import OplistCore

@Test("GitHub CLI receives literal query data")
func literalData() {
    let query = #"is:pr author:@me "hello world" sort:created-desc org:sample"#
    let args = GitHubCLI.arguments("document", variables: ["q": query])
    #expect(args.suffix(2) == ["-f", "q=" + query])
    #expect(!args.contains("-F"))
}

private func fixture(_ id: String, moreReviews: Bool = false, checks: String = "SUCCESS") -> String {
    """
    {"__typename":"PullRequest","id":"\(id)","number":7,"title":"PR \(id)","state":"OPEN",
     "url":"https://github.com/demo/\(id)/pull/7","repository":{"nameWithOwner":"demo/\(id)"},
     "createdAt":"2026-12-22T07:00:00Z","updatedAt":"2026-12-22T07:30:00Z","isDraft":false,
     "latestOpinionatedReviews":{"pageInfo":{"hasNextPage":\(moreReviews),"endCursor":"r"},
       "nodes":[{"state":"APPROVED"},{"state":"DISMISSED"},{"state":"CHANGES_REQUESTED"}]},
     "commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"\(checks)"}}}]}}
    """
}

private func page(_ nodes: [String], more: Bool) -> Data {
    Data("""
    {"data":{"search":{"issueCount":4,"nodes":[\(nodes.joined(separator: ","))],
    "pageInfo":{"hasNextPage":\(more),"endCursor":"second"}}}}
    """.utf8)
}

@Test("Keep GitHub order, skip issues, remove duplicate node IDs, and count additional review pages")
func pagination() async throws {
    let service = GitHub { _, args in
        if args["id"] == "z" {
            #expect(args["cursor"] == "r")
            return Data(#"{"data":{"node":{"latestOpinionatedReviews":{"pageInfo":{"hasNextPage":false},"nodes":[{"state":"APPROVED"}]}}}}"#.utf8)
        }
        #expect(args["q"] == Preset.baseQuery)
        if args["cursor"] == "second" {
            return page([fixture("z"), fixture("a", checks: "FAILURE")], more: false)
        }
        return page([fixture("z", moreReviews: true), #"{"__typename":"Issue"}"#, "null"], more: true)
    }
    let result = try await service.search(Preset.baseQuery)
    #expect(result.items.map(\.id) == ["z", "a"])
    #expect(result.items.map(\.approvals) == [2, 1])
    #expect(result.items.map(\.checks) == [.success, .failed])
    #expect(!result.limited)
}

@Test("Errors and invalid responses do not masquerade as zero search results")
func badResults() async {
    let failures = [
        Data("invalid".utf8),
        Data(#"{"errors":[{"message":"rate limit"}],"data":null}"#.utf8),
        page([fixture("a").replacingOccurrences(of: "github.com", with: "example.com")], more: false),
        page([], more: true)
    ]
    for data in failures {
        let service = GitHub { _, _ in data }
        await #expect(throws: GitHubFailure.self) { try await service.search("is:pr") }
    }
}

@Test("Show a separate state for unavailable CI")
func missingChecks() async throws {
    let service = GitHub { _, _ in
        let node = fixture("none").replacingOccurrences(of: #"{"state":"SUCCESS"}"#, with: "null")
        return page([node], more: false)
    }
    let result = try await service.search("is:pr")
    #expect(result.items.first?.checks == CIStatus.none)
}

@Test("Live search returns only matching PRs in GitHub order", .enabled(if: ProcessInfo.processInfo.environment["OPLIST_LIVE_TEST"] == "1"))
func liveSearch() async throws {
    let client = GitHub()
    let defaults = Preset.defaults()
    for preset in defaults {
        let results = try await client.search(preset.query)
        print("Oplist live \(preset.name) \(results.items.count) results")
        #expect(results.items.allSatisfy { $0.state == "OPEN" })
        #expect(results.items.allSatisfy { $0.url.host == "github.com" })
        #expect(zip(results.items, results.items.dropFirst()).allSatisfy { $0.createdAt >= $1.createdAt })
        if preset.query.hasSuffix("draft:false") {
            #expect(results.items.allSatisfy { !$0.isDraft })
        }
        if preset.query.hasSuffix("draft:true") {
            #expect(results.items.allSatisfy { $0.isDraft })
        }
    }
}
