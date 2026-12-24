import Foundation
import Testing
@testable import OplistCore

private actor Responses: PRSearching {
    private var waiting: [CheckedContinuation<ResultPage, Error>] = []
    private(set) var calls = [String]()

    func search(_ query: String) async throws -> ResultPage {
        calls.append(query)
        return try await withCheckedThrowingContinuation { waiting.append($0) }
    }

    func complete(_ index: Int = 0, limited: Bool = false, items: [PullRequest] = []) {
        waiting.remove(at: index).resume(returning: ResultPage(items: items, limited: limited))
    }

    func fail() {
        waiting.removeFirst().resume(throwing: GitHubFailure.network)
    }
}

actor ClockStub {
    private(set) var delays = [Duration]()
    private var waits = [CheckedContinuation<Void, Never>]()
    func wait(_ duration: Duration) async {
        delays.append(duration)
        await withCheckedContinuation { waits.append($0) }
    }
    func tick() { waits.removeFirst().resume() }
}

@MainActor
func eventually(_ predicate: @MainActor () async -> Bool) async throws {
    for _ in 0..<300 {
        if await predicate() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    throw TestFailure.timedOut
}
private enum TestFailure: Error { case timedOut }

@MainActor
private func withStorage(_ test: @MainActor (UserDefaults) async throws -> Void) async throws {
    let name = "OplistTest-" + UUID().uuidString
    let storage = try #require(UserDefaults(suiteName: name))
    defer { storage.removePersistentDomain(forName: name) }
    try await test(storage)
}

@MainActor @Test("Presets, selection, preferences, and independent scroll anchors survive restarts")
func persistence() async throws {
    try await withStorage { store in
        let model = Dashboard(defaults: store)
        let original = try #require(model.selected)
        #expect(original.query == "is:pr author:@me state:open archived:false sort:created-desc")
        #expect(model.settings.presets.prefix(5).allSatisfy { $0.query.hasPrefix(Preset.baseQuery) })
        #expect(model.settings.presets.count == 8)
        #expect(model.settings.presets.suffix(3).map(\.query) == [
            "is:pr state:open archived:false user-review-requested:@me sort:updated-desc",
            "is:pr state:open archived:false review-requested:@me sort:updated-desc",
            Preset.baseQuery + " review:changes_requested"
        ])
        #expect(model.settings.interval == .minute)
        model.remember("first", for: original)
        let added = Preset(name: " My work ", query: "  repo:owner/repo is:pr  ")
        #expect(model.save(added))
        let trimmed = try #require(model.selected)
        #expect(trimmed.name == "My work")
        #expect(trimmed.query == "repo:owner/repo is:pr")
        model.remember("second", for: trimmed)
        model.togglePin()
        model.toggleQuery()
        model.setInterval(.fiveMinutes)
        model.stop()
        let restored = Dashboard(defaults: store)
        #expect(restored.settings == model.settings)
        #expect(restored.anchor(for: original.id) == "first")
        #expect(restored.anchor(for: added.id) == "second")
        var changed = trimmed
        changed.name = "Renamed"
        #expect(restored.save(changed))
        #expect(restored.anchor(for: added.id) == "second")
        changed.query += " draft:false"
        #expect(restored.save(changed))
        restored.remember("stale", for: trimmed)
        #expect(restored.anchor(for: added.id) == nil)
        #expect(restored.settings.presets.count == Preset.defaults().count + 1)
        restored.delete(added.id)
        #expect(restored.selected != nil && restored.selected != changed)
        for preset in restored.settings.presets { restored.delete(preset.id) }
        let empty = Dashboard(defaults: store)
        #expect(empty.settings.presets.isEmpty)
        #expect(empty.selected == nil)
        #expect(empty.save(added))
        #expect(empty.selected?.id == added.id)
    }
}

@MainActor @Test("Empty and duplicate preset names cannot overwrite existing presets")
func validation() async throws {
    try await withStorage { store in
        let model = Dashboard(defaults: store)
        for preset in [Preset(name: " ", query: "is:pr"), Preset(name: "draft", query: "is:pr"), Preset(name: "x", query: "\n")] {
            #expect(!model.save(preset))
        }
        #expect(model.settings.presets.count == Preset.defaults().count)
    }
}

@MainActor @Test("Settings from older versions keep their presets and each layout remembers its own anchor")
func groupingMigration() async throws {
    try await withStorage { store in
        let preset = Preset(name: "Custom", query: "is:pr repo:demo/one")
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Preferences(presets: [preset]))) as? JSONObject)
        old.removeValue(forKey: "groupByRepository")
        old.removeValue(forKey: "labelRules")
        old.removeValue(forKey: "addedReviewPresets")
        old["interval"] = 300
        old["pinned"] = true
        store.set(try JSONSerialization.data(withJSONObject: old), forKey: "dashboard.settings.v1")
        let model = Dashboard(defaults: store)
        #expect(model.selected == preset)
        #expect(model.settings.presets.dropFirst().map(\.query) == Preset.reviewPresets().map(\.query))
        #expect(model.settings.interval == .fiveMinutes)
        #expect(model.settings.pinned)
        #expect(!model.settings.groupByRepository)
        #expect(model.settings.labelRules.isEmpty)
        model.remember("flat-row", for: preset)
        model.setGrouping(true)
        #expect(model.anchor(for: preset.id) == nil)
        model.remember("group-row", for: preset)
        model.flushAnchors()
        let restored = Dashboard(defaults: store)
        #expect(restored.settings.groupByRepository)
        #expect(restored.anchor(for: preset.id) == "group-row")
        restored.setGrouping(false)
        #expect(restored.anchor(for: preset.id) == "flat-row")
        restored.delete(preset.id)
        #expect(restored.anchor(for: preset.id) == nil)
        restored.setGrouping(true)
        #expect(restored.anchor(for: preset.id) == nil)
    }
}

@MainActor @Test("Upgrade appends only missing review presets once and respects subsequent edits and deletions")
func reviewPresets() async throws {
    try await withStorage { store in
        let custom = Preset(name: "Custom", query: "is:pr repo:demo/one")
        let existing = Preset(name: "Inbox", query: "state:open  archived:false USER-REVIEW-REQUESTED:@me is:pr sort:updated-desc")
        let collision = Preset(name: "変更依頼あり", query: "is:pr repo:demo/two")
        var original = Preferences(presets: [custom, existing, collision])
        original.selectedID = existing.id
        original.interval = .off
        original.groupByRepository = true
        original.labelRules = [LabelRule(label: "urgent", text: "Review", color: .orange)]
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? JSONObject)
        old.removeValue(forKey: "addedReviewPresets")
        store.set(try JSONSerialization.data(withJSONObject: old), forKey: "dashboard.settings.v1")
        let model = Dashboard(defaults: store)
        let extra = try #require(model.settings.presets.last)
        #expect(extra.query == Preset.reviewPresets()[1].query)
        original.presets.append(extra)
        #expect(model.settings == original)
        let next = Dashboard(defaults: store)
        #expect(next.settings == model.settings)
        next.delete(extra.id)
        next.delete(existing.id)
        #expect(Dashboard(defaults: store).settings.presets == [custom, collision])
    }
}

private func samplePR(
    _ id: String, approvals: [String] = [], requests: [String]? = [], comments: Int? = 0,
    ci: CIStatus = .pending, draft: Bool = false, changesRequested: Bool = false, state: String = "OPEN"
) -> PullRequest {
    let url = URL(string: "https://github.com/demo/project/pull/123")!
    return PullRequest(
        id: id, title: "Example subject", repository: "demo/project", number: 123, url: url, labels: [],
        approvers: approvals.map { Approval(login: $0, submittedAt: nil, url: nil) },
        reviewRequests: requests.map { names in
            ReviewRequests(reviewers: names.map { .init(name: $0, kind: .user, previouslyApproved: false) },
                           totalCount: names.count)
        },
        commentCount: comments, ci: CIReport(status: ci), createdAt: Date(), updatedAt: Date(),
        isDraft: draft, state: state, changesRequested: changesRequested
    )
}

@MainActor @Test("Changes survive polls, failures and restarts until each visible row is acknowledged")
func trackChanges() async throws {
    try await withStorage { store in
        let service = Responses()
        @MainActor func load(_ model: Dashboard, _ rows: [PullRequest]) async throws {
            let count = await service.calls.count
            model.refresh()
            try await eventually { await service.calls.count == count + 1 }
            await service.complete(items: rows)
            try await eventually { !model.loading }
        }
        let model = Dashboard(defaults: store, github: service)
        let preset = try #require(model.selected)
        let first = samplePR("one", requests: ["sample-reviewer"], comments: 2, draft: true)
        let next = samplePR("one", approvals: ["sample-reviewer"], comments: 3, ci: .failed, changesRequested: true)
        let extra = samplePR("two")
        try await load(model, [first])
        #expect(model.changes.isEmpty)
        try await load(model, [next, extra])
        let changes: [PRChange] = [.approvals(0, 1), .requests(1, 0), .changesRequested(true),
                                   .checks(.pending, .failed), .comments(2, 3), .draft(false)]
        #expect(model.changes == ["one": changes, "two": [.added]])
        try await load(model, [extra, next])
        model.refresh()
        try await eventually { await service.calls.count == 4 }
        await service.fail()
        try await eventually { model.error != nil }
        #expect(model.changes == ["one": changes, "two": [.added]])

        model.stop()
        let resumed = Dashboard(defaults: store, github: service)
        try await load(resumed, [extra, next])
        #expect(resumed.changes == model.changes)
        resumed.markRead([first], in: preset.id)
        resumed.markRead([next], in: UUID())
        #expect(resumed.changes == model.changes)
        resumed.markRead([next], in: preset.id)
        #expect(resumed.changes == ["two": [.added]])
        resumed.stop()
        let data = try #require(store.data(forKey: ChangeHistory.key(for: preset.id)))
        for value in ["sample-reviewer", "Example subject", "demo/project", "https://github.com"] {
            #expect(data.range(of: Data(value.utf8)) == nil)
        }
        let reopened = Dashboard(defaults: store, github: service)
        try await load(reopened, [next, samplePR("two", ci: .success)])
        #expect(reopened.changes == ["two": [.added, .checks(.pending, .success)]])
        try await load(reopened, [first, extra])
        reopened.markRead([first, extra], in: preset.id)
        #expect(reopened.changes.isEmpty)
        try await load(reopened, [first, extra])
        #expect(reopened.changes.isEmpty)
    }
}

@MainActor @Test("Separate histories start on successful searches, reset on query changes and clear on deletion")
func historyScope() async throws {
    try await withStorage { store in
        let service = Responses()
        let model = Dashboard(defaults: store, github: service)
        var preset = try #require(model.selected)
        let key = ChangeHistory.key(for: preset.id)
        let other = model.settings.presets[1]
        let row = samplePR("pr")
        @MainActor func load(_ rows: [PullRequest]) async throws {
            let count = await service.calls.count
            model.refresh()
            try await eventually { await service.calls.count == count + 1 }
            await service.complete(items: rows)
            try await eventually { !model.loading }
        }
        model.refresh()
        try await eventually { await service.calls.count == 1 }
        await service.fail()
        try await eventually { !model.loading }
        #expect(store.data(forKey: key) == nil)
        try await load([])
        try await load([row])
        #expect(model.changes == ["pr": [.added]])
        model.choose(other.id)
        try await load([row])
        #expect(model.changes.isEmpty)
        model.choose(preset.id)
        preset.name = "Renamed"
        #expect(model.save(preset))
        #expect(model.changes == ["pr": [.added]])
        preset.query += " draft:false"
        #expect(model.save(preset))
        #expect(model.changes.isEmpty)
        #expect(store.data(forKey: key) == nil)
        try await load([row])
        #expect(model.changes.isEmpty)
        try await eventually {
            store.data(forKey: key) != nil && store.data(forKey: ChangeHistory.key(for: other.id)) != nil
        }
        model.delete(preset.id)
        #expect(store.data(forKey: key) == nil)
        #expect(store.data(forKey: ChangeHistory.key(for: other.id)) != nil)
    }
}

@MainActor @Test("Ignore timing, order and missing counts but track reviewer substitutions and net changes")
func comparison() async throws {
    try await withStorage { store in
        var history = ChangeHistory(for: UUID(), defaults: store)
        history.update([samplePR("one", approvals: ["alpha", "beta"], requests: nil, comments: nil)])
        history.update([samplePR("one", approvals: ["BETA", "alpha"], requests: ["one", "two"], comments: 3)])
        #expect(history.changes.isEmpty)
        history.update([samplePR("one", approvals: ["beta", "alpha"], requests: ["two", "one"], comments: 3)])
        #expect(history.changes.isEmpty)
        history.update([samplePR("one", approvals: ["beta", "alpha"], requests: nil, comments: nil)])
        #expect(history.changes.isEmpty)
        history.update([samplePR("one", approvals: ["gamma", "alpha"], requests: ["one", "three"],
                                 comments: 4, state: "CLOSED")])
        #expect(history.changes["one"] == [.approvals(2, 2), .requests(2, 2), .comments(3, 4), .state("OPEN", "CLOSED")])
        history.update([samplePR("one", approvals: ["beta", "alpha"], requests: ["one", "two"], comments: 5)])
        #expect(history.changes["one"] == [.comments(3, 5)])
        history.update([samplePR("one", approvals: ["beta", "alpha"], requests: ["one", "two"], comments: 3)])
        #expect(history.changes.isEmpty)
        history.update([])
        history.update([samplePR("one")])
        #expect(history.changes["one"] == [.added])
    }
}

@MainActor @Test("Identical results update the fetch metadata and reuse the listing until its inputs change")
func reuseListing() async throws {
    try await withStorage { store in
        let service = Responses()
        let model = Dashboard(defaults: store, github: service)
        let id = try #require(model.selected?.id)
        let first = samplePR("one")
        let second = samplePR("two")
        let updated = samplePR("one", ci: .success)
        @MainActor func load(_ rows: [PullRequest], limited: Bool = false) async throws {
            let count = await service.calls.count
            model.refresh()
            try await eventually { await service.calls.count == count + 1 }
            await service.complete(limited: limited, items: rows)
            try await eventually { !model.loading }
        }
        try await load([first])
        let original = model.listing(filter: "", changesOnly: false)
        try await load([updated, second])
        let snapshot = try #require(model.result)
        let timestamp = snapshot.timestamp
        let current = model.listing(filter: "", changesOnly: false)
        #expect(current !== original)
        #expect(current.items == [updated, second])
        try await load([updated, second], limited: true)
        #expect(model.result === snapshot)
        #expect(snapshot.timestamp > timestamp)
        #expect(snapshot.limited)
        #expect(model.listing(filter: "", changesOnly: false) === current)
        #expect(model.changes == ["one": [.checks(.pending, .success)], "two": [.added]])
        model.setGrouping(true)
        #expect(model.listing(filter: "", changesOnly: false).groups.count == 1)
        #expect(model.listing(filter: "absent", changesOnly: false).items.isEmpty)
        let pending = model.listing(filter: "subject", changesOnly: true)
        #expect(pending.items == [updated, second])
        model.markRead([updated], in: id)
        #expect(model.listing(filter: "subject", changesOnly: true).items == [second])
        model.markRead([second], in: id)
        #expect(model.listing(filter: "subject", changesOnly: true).items.isEmpty)
        try await load([updated, second])
        #expect(model.changes.isEmpty)
        #expect(!snapshot.limited)
        try await eventually {
            var history = ChangeHistory(for: id, defaults: store)
            guard store.data(forKey: ChangeHistory.key(for: id)) != nil else { return false }
            return !history.update([updated, second]) && history.changes.isEmpty
        }
    }
}

@MainActor @Test("Pending writes cannot restore removed results after a query edit or deletion")
func discardPendingWrites() async throws {
    try await withStorage { store in
        let service = Responses()
        let model = Dashboard(defaults: store, github: service)
        let presets = Array(model.settings.presets.prefix(2))
        for (index, preset) in presets.enumerated() {
            model.choose(preset.id)
            model.refresh()
            try await eventually { await service.calls.count == index + 1 }
            await service.complete(items: [samplePR("one")])
            try await eventually { !model.loading }
            model.remember("one", for: preset)
            model.remember("two", for: preset)
            #expect(model.anchor(for: preset.id) == "two")
            #expect(Dashboard(defaults: store).anchor(for: preset.id) == nil)
            if index == 0 {
                var edited = preset
                edited.query += " draft:false"
                #expect(model.save(edited))
            } else {
                model.delete(preset.id)
            }
        }
        try await Task.sleep(for: .milliseconds(350))
        model.stop()
        let restored = Dashboard(defaults: store)
        for preset in presets {
            #expect(restored.anchor(for: preset.id) == nil)
            #expect(store.data(forKey: ChangeHistory.key(for: preset.id)) == nil)
        }
    }
}

@MainActor @Test("Decorate exact label matches in rule order, independently of label order and case")
func labelRules() async throws {
    try await withStorage { store in
        let model = Dashboard(defaults: store)
        let previous = model.settings
        let a = PRLabel(id: "a", name: "Area: UI", color: "00ff00")
        let b = PRLabel(id: "b", name: "bug", color: "ff0000")
        #expect(model.settings.firstRule(for: [a, b]) == nil)
        let bug = try #require(model.saveRule(LabelRule(label: " BUG ", text: " Fix ", color: .red)))
        let ui = try #require(model.saveRule(LabelRule(label: "area: ui", text: "Design", highlight: false)))
        #expect(bug.label == "BUG")
        #expect(bug.text == "Fix")
        #expect(model.settings.firstRule(for: [a, b]) == bug)
        #expect(model.settings.firstRule(for: [b, a]) == bug)
        #expect(model.settings.firstRule(for: [a]) == ui)
        #expect(model.settings.firstRule(for: []) == nil)
        #expect(model.settings.firstRule(for: [PRLabel(id: "c", name: "debug", color: "ffffff")]) == nil)
        #expect(!model.moveRule(ui.id, to: 2))
        #expect(model.moveRule(ui.id, to: 0))
        let restored = Dashboard(defaults: store)
        #expect(restored.settings.firstRule(for: [b, a]) == ui)
        var changed = ui
        changed.enabled = false
        #expect(restored.saveRule(changed) == changed)
        #expect(restored.settings.firstRule(for: [a, b]) == bug)
        #expect(restored.settings.firstRule(for: [a]) == nil)
        restored.deleteRule(ui.id)
        restored.deleteRule(bug.id)
        #expect(Dashboard(defaults: store).settings == previous)
    }
}

@MainActor @Test("Reject blank, duplicate and multiline label rules without changing existing settings")
func invalidRules() async throws {
    try await withStorage { store in
        let model = Dashboard(defaults: store)
        let rule = LabelRule(label: "docs", text: "Documentation")
        model.saveRule(rule)
        for draft in [
            LabelRule(label: " DOCS ", text: "Duplicate"),
            LabelRule(label: " ", text: "Missing"),
            LabelRule(label: "ui", text: "   "),
            LabelRule(label: "a\nb", text: "Two"),
            LabelRule(label: "ui", text: String(repeating: "x", count: 41))
        ] {
            #expect(model.saveRule(draft) == nil)
        }
        #expect(model.settings.labelRules == [rule])
    }
}

@Test("Repository sections match navigation, honor search order and keep equal names under different owners separate")
func repositoryListing() {
    func row(_ repo: String, _ number: Int, _ title: String) -> PullRequest {
        let url = URL(string: "https://github.com/\(repo)/pull/\(number)")!
        return PullRequest(id: url.absoluteString, title: title, repository: repo, number: number, url: url,
                           labels: [], approvers: [], reviewRequests: nil, commentCount: nil, ci: CIReport(status: .success),
                           createdAt: Date(), updatedAt: Date(),
                           isDraft: false, state: "OPEN", changesRequested: false)
    }
    let items = [row("z/ui", 3, "Theme"), row("a/ui", 3, "Tests"), row("z/ui", 2, "Fix"),
                 row("a/api", 5, "Fix"), row("a/ui", 1, "Tests")]
    let flat = PRListing(items, filter: "", groupByRepository: false)
    #expect(flat.groups.isEmpty)
    #expect(flat.items == items)
    let grouped = PRListing(items, filter: "", groupByRepository: true)
    #expect(grouped.groups.map(\.id) == ["z/ui", "a/ui", "a/api"])
    #expect(grouped.groups.map { $0.items.count } == [2, 2, 1])
    #expect(grouped.items == [items[0], items[2], items[1], items[4], items[3]])
    var reads = 0
    func readAnchor() -> String? {
        reads += 1
        return items[1].id
    }
    #expect(grouped.target(selected: items[2].id, offset: 1, anchor: readAnchor()) == items[1])
    #expect(grouped.target(selected: items[0].id, offset: -1, anchor: readAnchor()) == items[0])
    #expect(grouped.target(selected: items[3].id, offset: 1, anchor: readAnchor()) == items[3])
    #expect(reads == 0)
    #expect(grouped.target(selected: "missing", offset: 0, anchor: readAnchor()) == items[1])
    #expect(reads == 1)
    let filtered = PRListing(items, filter: " FIX ", groupByRepository: true)
    #expect(filtered.groups.map(\.id) == ["z/ui", "a/api"])
    #expect(filtered.items == [items[2], items[3]])
    #expect(filtered.target(selected: nil, offset: 1, anchor: readAnchor()) == items[2])
    #expect(PRListing([], filter: "", groupByRepository: false)
        .target(selected: nil, offset: 0, anchor: readAnchor()) == nil)
    #expect(reads == 2)
    #expect(PRListing(items, filter: "#3", groupByRepository: true).groups.count == 2)
    #expect(PRListing(items, filter: "empty", groupByRepository: true).groups.isEmpty)
}

@MainActor @Test("Ignore late network results and keep only the current preset's previous results on failure")
func race() async throws {
    try await withStorage { store in
        let service = Responses()
        let model = Dashboard(defaults: store, github: service)
        model.setInterval(.off)
        model.start()
        try await eventually { await service.calls.count == 1 }
        let second = model.settings.presets[1]
        model.choose(second.id)
        try await eventually { await service.calls.count == 2 }
        await service.complete(1, limited: true)
        try await eventually { !model.loading }
        await service.complete()
        try await Task.sleep(for: .milliseconds(20))
        #expect(model.result?.limited == true)
        let previous = model.result?.timestamp
        model.refresh()
        model.refresh()
        try await eventually { await service.calls.count == 3 }
        await service.fail()
        try await eventually { model.error != nil }
        #expect(model.result?.timestamp == previous)
        var modified = second
        modified.query = "is:pr repo:test/another"
        #expect(model.save(modified))
        #expect(model.result == nil)
        try await eventually { await service.calls.count == 4 }
        await service.complete()
        try await eventually { !model.loading }
        #expect(model.error == nil)
        model.stop()
    }
}

@MainActor @Test("Automatic refresh waits for the previous fetch and respects interval and stop changes")
func polling() async throws {
    try await withStorage { store in
        let service = Responses()
        let clock = ClockStub()
        let model = Dashboard(defaults: store, github: service, sleep: { await clock.wait($0) })
        model.start()
        try await eventually { await service.calls.count == 1 }
        #expect(await clock.delays.isEmpty)
        await service.complete()
        try await eventually { await clock.delays == [.seconds(60)] }
        await clock.tick()
        try await eventually { await service.calls.count == 2 }
        model.setInterval(.threeMinutes)
        await service.fail()
        try await eventually { await clock.delays.last == .seconds(180) }
        model.setInterval(.off)
        await clock.tick()
        try await Task.sleep(for: .milliseconds(30))
        #expect(await service.calls.count == 2)
        model.setInterval(.minute)
        try await eventually { await clock.delays.count == 3 }
        await clock.tick()
        try await eventually { await service.calls.count == 3 }
        model.setInterval(.off)
        await service.complete()
        try await eventually { !model.loading }
        #expect(model.error == nil)
        model.stop()
    }
}

@Test("Process completion drains large output and supports a timeout")
func processCompletion() async throws {
    let head = URL(fileURLWithPath: "/usr/bin/head")
    for _ in 0..<6 {
        let bytes = try await GitHubCLI.run(head, arguments: ["-c", "131072", "/dev/zero"])
        #expect(bytes.count == 131072)
    }
    await #expect(throws: GitHubFailure.self) {
        try await GitHubCLI.run(URL(fileURLWithPath: "/bin/sleep"), arguments: ["5"], timeout: .milliseconds(100))
    }
}
