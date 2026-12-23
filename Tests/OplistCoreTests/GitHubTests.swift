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

private func fixture(_ id: String, moreReviews: Bool = false, checks: String = "SUCCESS",
                     labels: String = #"{"nodes":[],"pageInfo":{"hasNextPage":false}}"#,
                     contexts: String = "null",
                     requests: String = #"{"totalCount":0,"nodes":[]}"#,
                     reviews: String = #"[{"state":"APPROVED","author":{"login":"first-reviewer"}},{"state":"DISMISSED"},{"state":"CHANGES_REQUESTED"}]"#) -> String {
    """
    {"__typename":"PullRequest","id":"\(id)","number":7,"title":"PR \(id)","state":"OPEN",
     "url":"https://github.com/demo/\(id)/pull/7","repository":{"nameWithOwner":"demo/\(id)"},
     "createdAt":"2026-12-22T07:00:00Z","updatedAt":"2026-12-22T07:30:00Z","isDraft":false,
     "labels":\(labels),"totalCommentsCount":4,
     "reviewRequests":\(requests),
     "latestOpinionatedReviews":{"pageInfo":{"hasNextPage":\(moreReviews),"endCursor":"r"},
       "nodes":\(reviews)},
     "statusCheckRollup":{"state":"\(checks)","contexts":\(contexts)}}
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
    let service = GitHub { document, args in
        #expect(document.contains("state author { login } submittedAt url"))
        if args["id"] == "z" {
            #expect(args["cursor"] == "r")
            return Data("""
            {"data":{"node":{"latestOpinionatedReviews":{"pageInfo":{"hasNextPage":false},
              "nodes":[{"state":"APPROVED","author":{"login":"second-reviewer"},
                        "url":"https://github.com/demo/z/pull/7#pullrequestreview-42"}]}}}}
            """.utf8)
        }
        #expect(args["q"] == Preset.baseQuery)
        #expect(document.contains("totalCommentsCount"))
        if args["cursor"] == "second" {
            return page([fixture("z"), fixture("a", checks: "FAILURE")], more: false)
        }
        let requests = #"{"totalCount":1,"nodes":[{"requestedReviewer":{"__typename":"User","login":"Second-Reviewer"}}]}"#
        return page([fixture("z", moreReviews: true, requests: requests), #"{"__typename":"Issue"}"#, "null"], more: true)
    }
    let result = try await service.search(Preset.baseQuery)
    #expect(result.items.map(\.id) == ["z", "a"])
    #expect(result.items.map(\.approvals) == [2, 1])
    #expect(result.items.map(\.commentCount) == [4, 4])
    #expect(result.items.first?.approvers.map(\.login) == ["first-reviewer", "second-reviewer"])
    #expect(result.items.first?.approvers.last?.url?.fragment == "pullrequestreview-42")
    #expect(result.items.first?.reviewRequests?.reviewers.first?.previouslyApproved == true)
    #expect(result.items.map(\.checks) == [.success, .failed])
    #expect(!result.limited)
}

@Test("Approval counts and details use the same decisive reviews from the list request")
func approvers() async throws {
    let reviews = """
    [{"state":"APPROVED","author":{"login":"reviewer-a"},"submittedAt":"2026-12-22T07:20:00Z",
      "url":"https://github.com/demo/web/pull/7#pullrequestreview-15"},
     {"state":"CHANGES_REQUESTED","author":{"login":"reviewer-b"}},
     {"state":"DISMISSED","author":{"login":"reviewer-c"}},
     {"state":"COMMENTED","author":{"login":"reviewer-d"}},null,
     {"state":"APPROVED","author":{"login":"reviewer-e"}}]
    """
    let service = GitHub { _, args in
        #expect(args == ["q": Preset.baseQuery])
        return page([fixture("web", reviews: reviews), fixture("empty", reviews: "[]")], more: false)
    }
    let result = try await service.search(Preset.baseQuery)
    #expect(result.items.map(\.approvals) == [2, 0])
    let pr = try #require(result.items.first)
    #expect(pr.approvers.map(\.login) == ["reviewer-a", "reviewer-e"])
    #expect(pr.approvers.first?.submittedAt?.ISO8601Format() == "2026-12-22T07:20:00Z")
    #expect(pr.approvers.first?.url?.absoluteString == pr.url.absoluteString + "#pullrequestreview-15")
    #expect(result.items.last?.approvers.isEmpty == true)
}

@Test("Keep anonymous approvals in the count and link only to reviews of the same pull request")
func unavailableApprovers() async throws {
    let reviews = """
    [{"state":"APPROVED","author":null,"url":"https://github.com/demo/web/pull/70#pullrequestreview-1"},
     {"state":"APPROVED","author":{"login":"  "},"url":"https://example.org/demo/web/pull/7#pullrequestreview-2"},
     {"state":"APPROVED","author":{"login":"build-bot"},"url":"custom:open"}]
    """
    let service = GitHub { _, _ in page([fixture("web", reviews: reviews)], more: false) }
    let result = try await service.search(Preset.baseQuery)
    let pr = try #require(result.items.first)
    #expect(pr.approvals == 3)
    #expect(pr.approvers.map(\.login) == [nil, nil, "build-bot"])
    #expect(pr.approvers.allSatisfy { $0.url == nil })
}

@Test("Only outstanding requests appear alongside approvals, including teams and repeat requests")
func pendingReviewers() async throws {
    let requests = """
    {"totalCount":5,"nodes":[
      {"requestedReviewer":{"__typename":"User","login":"new-reviewer"}},
      {"requestedReviewer":{"__typename":"Team","combinedSlug":"demo/design"}},
      {"requestedReviewer":{"__typename":"Bot","login":"build-bot"}},
      {"requestedReviewer":{"__typename":"EnterpriseTeam","slug":"mobile"}},
      {"requestedReviewer":{"__typename":"User","login":"First-Reviewer"}}
    ]}
    """
    let service = GitHub { document, args in
        #expect(document.contains("reviewRequests(first: 100)"))
        #expect(document.contains("requestedReviewer"))
        #expect(args == ["q": Preset.baseQuery])
        return page([fixture("web", requests: requests), fixture("no-requests")], more: false)
    }
    let result = try await service.search(Preset.baseQuery)
    #expect(result.items.map(\.approvals) == [1, 1])
    let pending = try #require(result.items.first?.reviewRequests)
    #expect(pending.totalCount == 5)
    #expect(pending.reviewers.map(\.kind) == [.user, .team, .bot, .team, .user])
    #expect(pending.reviewers.map(\.name) == ["new-reviewer", "demo/design", "build-bot", "mobile", "First-Reviewer"])
    #expect(pending.reviewers.map(\.previouslyApproved) == [false, false, false, false, true])
    #expect(result.items.last?.reviewRequests?.totalCount == 0)
}

@Test("Keep requests visible at zero approvals and distinguish unavailable or partial reviewer data")
func pendingWithoutApprovals() async throws {
    let requests = """
    {"totalCount":103,"nodes":[
      {"requestedReviewer":{"__typename":"User","login":"reviewer"}},
      {"requestedReviewer":null},null,{"requestedReviewer":{"__typename":"FutureType"}}
    ]}
    """
    let service = GitHub { _, args in
        #expect(args == ["q": Preset.baseQuery])
        return page([fixture("web", requests: requests, reviews: "[]"), fixture("missing", requests: "null")], more: false)
    }
    let result = try await service.search(Preset.baseQuery)
    let pr = try #require(result.items.first)
    #expect(pr.approvals == 0)
    let pending = try #require(pr.reviewRequests)
    #expect(pending.totalCount == 103)
    #expect(pending.reviewers.map(\.name) == ["reviewer", nil, nil, nil])
    #expect(pending.reviewers.dropFirst().allSatisfy { $0.kind == .unknown })
    #expect(result.items.last?.reviewRequests == nil)
    #expect(result.items.last?.approvals == 1)
}

@Test("Load label names and colors with the PRs, including empty and unavailable labels")
func pullRequestLabels() async throws {
    let labels = """
    {"nodes":[{"id":"one","name":"bug","color":"d73a4a"},null,
              {"id":"two","name":"needs review","color":"FBCA04"}],"pageInfo":{"hasNextPage":false}}
    """
    let service = GitHub { document, args in
        #expect(document.contains("labels(first: 100)"))
        #expect(args == ["q": Preset.baseQuery])
        return page([fixture("web", labels: labels), fixture("empty"), fixture("missing", labels: "null")], more: false)
    }
    let result = try await service.search(Preset.baseQuery)
    let first = try #require(result.items.first)
    #expect(first.labels.map(\.name) == ["bug", "needs review"])
    #expect(first.labels.map(\.color) == ["d73a4a", "FBCA04"])
    #expect(result.items.dropFirst().allSatisfy { $0.labels.isEmpty })
    let grouped = PRListing(result.items, filter: "", groupByRepository: true)
    #expect(grouped.groups.first?.items.first?.labels == first.labels)
}

@Test("Follow label pages in GitHub order without duplicating labels or changing approval counts")
func labelPagination() async throws {
    let service = GitHub { document, args in
        if args["id"] == "web" {
            #expect(document.contains("labels(first: 100, after: $cursor)"))
            #expect(args["cursor"] == "next")
            return Data("""
            {"data":{"node":{"labels":{"nodes":[{"id":"a","name":"bug","color":"d73a4a"},
              {"id":"b","name":"docs","color":"0075ca"}],"pageInfo":{"hasNextPage":false}}}}}
            """.utf8)
        }
        let labels = """
        {"nodes":[{"id":"a","name":"bug","color":"d73a4a"}],"pageInfo":{"hasNextPage":true,"endCursor":"next"}}
        """
        return page([fixture("web", labels: labels)], more: false)
    }
    let result = try await service.search(Preset.baseQuery)
    #expect(result.items.first?.labels.map(\.id) == ["a", "b"])
    #expect(result.items.first?.approvals == 1)
}

@Test("Errors and invalid responses do not masquerade as zero search results")
func badResults() async {
    let failures = [
        Data("invalid".utf8),
        Data(#"{"errors":[{"message":"rate limit"}],"data":null}"#.utf8),
        page([fixture("a").replacingOccurrences(of: "github.com", with: "example.com")], more: false),
        page([fixture("a", labels: #"{"nodes":[],"pageInfo":{"hasNextPage":true}}"#)], more: false),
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
        let node = fixture("none").replacingOccurrences(of: #"{"state":"SUCCESS","contexts":null}"#, with: "null")
        return page([node], more: false)
    }
    let result = try await service.search("is:pr")
    #expect(result.items.first?.checks == CIStatus.none)
    #expect(result.items.first?.ci.checks.isEmpty == true)
}

@Test("Load job logs and legacy statuses with the list, showing problems before active and finished jobs")
func checkDetails() async throws {
    let log = "https://github.com/demo/web/actions/runs/123/job/456"
    let contexts = """
    {"totalCount":5,"nodes":[
      {"__typename":"CheckRun","id":"1","name":"build","status":"COMPLETED","conclusion":"SUCCESS"},
      {"__typename":"CheckRun","id":"2","name":"docs","status":"COMPLETED","conclusion":"SKIPPED"},
      {"__typename":"CheckRun","id":"3","name":"lint","status":"IN_PROGRESS","conclusion":null},
      {"__typename":"CheckRun","id":"4","name":"test","status":"COMPLETED","conclusion":"FAILURE",
       "checkSuite":{"workflowRun":{"workflow":{"name":"CI"}}},"title":"  2 tests failed  ",
       "detailsUrl":"\(log)","permalink":"https://github.com/demo/web/runs/456"},
      {"__typename":"StatusContext","id":"5","context":"preview","state":"ERROR",
       "description":"Could not deploy","targetUrl":"https://ci.example.org/preview"}
    ]}
    """
    let service = GitHub { document, args in
        #expect(!document.contains("commits(last:"))
        #expect(document.contains("contexts(first: 100)"))
        #expect(args == ["q": Preset.baseQuery])
        return page([fixture("web", checks: "FAILURE", contexts: contexts)], more: false)
    }
    let results = try await service.search(Preset.baseQuery)
    let pr = try #require(results.items.first)
    #expect(pr.checksURL.absoluteString == "https://github.com/demo/web/pull/7/checks")
    let checks = pr.ci.checks
    #expect(checks.map(\.phase) == [.failed, .error, .running, .success, .skipped])
    let first = try #require(checks.first)
    #expect(first.name == "test")
    #expect(first.workflow == "CI")
    #expect(first.summary == "2 tests failed")
    #expect(first.url?.absoluteString == log)
    #expect(first.hasJobLog)
    let status = try #require(checks.first { $0.name == "preview" })
    #expect(status.summary == "Could not deploy")
    #expect(status.url?.host == "ci.example.org")
    #expect(!status.hasJobLog)
}

@Test("A partial check page keeps the overall status and never triggers a second request")
func limitedChecks() async throws {
    actor Counter {
        var calls = 0
        func record() { calls += 1 }
    }
    let counter = Counter()
    let nodes = (1...100).map {
        #"{"__typename":"CheckRun","id":"\#($0)","name":"test","status":"COMPLETED","conclusion":"SUCCESS"}"#
    }
    let contexts = #"{"totalCount":101,"nodes":[\#(nodes.joined(separator: ","))]}"#
    let service = GitHub { _, _ in
        await counter.record()
        return page([fixture("web", checks: "FAILURE", contexts: contexts)], more: false)
    }
    let results = try await service.search(Preset.baseQuery)
    let report = try #require(results.items.first?.ci)
    #expect(report.status == .failed)
    #expect(report.checks.count == 100)
    #expect(report.totalCount == 101)
    #expect(await counter.calls == 1)
}

@Test("Ignore unusable links and tolerate missing, pending and unfamiliar check results")
func incompleteChecks() throws {
    let data = """
    {"state":"PENDING","contexts":{"totalCount":7,"nodes":[
      null,{"__typename":"FutureCheck"},
      {"__typename":"CheckRun","id":"a","name":"test","status":"QUEUED","title":"test",
       "detailsUrl":"file:///tmp/test","permalink":"https://github.com/demo/web/runs/6"},
      {"__typename":"CheckRun","id":"b","name":"deploy","conclusion":"TIMED_OUT","detailsUrl":"custom:open"},
      {"__typename":"CheckRun","id":"c","name":"unit","status":"FUTURE","detailsUrl":"https://user@localhost"},
      {"__typename":"StatusContext","id":"d","context":"lint","state":"PENDING","targetUrl":"http://example.org"},
      {"__typename":"CheckRun","id":"e","name":"build","conclusion":"CANCELLED"}
    ]}}
    """
    let ci = try JSONDecoder().decode(CIReport.self, from: Data(data.utf8))
    #expect(ci.status == .pending)
    #expect(ci.checks.map(\.phase) == [.timedOut, .pending, .queued, .unknown, .cancelled])
    #expect(ci.checks.compactMap(\.url).map(\.absoluteString) == ["https://github.com/demo/web/runs/6"])
    #expect(ci.checks.allSatisfy { $0.summary == nil && !$0.hasJobLog })
    #expect(ci.totalCount == 7)
}

@Test("Live search returns only matching PRs in GitHub order", .enabled(if: ProcessInfo.processInfo.environment["OPLIST_LIVE_TEST"] == "1"))
func liveSearch() async throws {
    let client = GitHub()
    let defaults = Preset.defaults()
    for preset in defaults {
        let results = try await client.search(preset.query)
        let labeled = results.items.filter { !$0.labels.isEmpty }
        let checks = results.items.flatMap(\.ci.checks)
        let approvers = results.items.flatMap(\.approvers)
        let requests = results.items.compactMap(\.reviewRequests)
        let requested = requests.reduce(0) { $0 + $1.totalCount }
        print("Oplist live \(preset.name) \(results.items.count) results, \(labeled.count) with labels, \(checks.count) checks, \(approvers.count) approvals, \(requested) requests")
        #expect(requests.allSatisfy { $0.reviewers.count <= $0.totalCount && $0.reviewers.count <= 100 })
        #expect(approvers.allSatisfy { $0.login != "" && ($0.url == nil || $0.url?.host == "github.com") })
        #expect(checks.allSatisfy { !$0.name.isEmpty && ($0.url == nil || $0.url?.scheme == "https") })
        #expect(labeled.allSatisfy { pr in pr.labels.allSatisfy { !$0.name.isEmpty && $0.color.count == 6 } })
        #expect(results.items.allSatisfy { $0.state == "OPEN" })
        #expect(results.items.allSatisfy { $0.url.host == "github.com" })
        let order = preset.query.contains("sort:updated-desc") ? \PullRequest.updatedAt : \PullRequest.createdAt
        let dates = results.items.map { $0[keyPath: order] }
        #expect(zip(dates, dates.dropFirst()).allSatisfy { $0 >= $1 })
        if preset.query.hasSuffix("draft:false") {
            #expect(results.items.allSatisfy { !$0.isDraft })
        }
        if preset.query.hasSuffix("draft:true") {
            #expect(results.items.allSatisfy { $0.isDraft })
        }
    }
}
