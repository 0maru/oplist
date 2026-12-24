import Foundation
import Observation

/// Keep the displayed rows stable when a poll only advances the fetch time.
@Observable @MainActor
public final class Snapshot {
    public let items: [PullRequest]
    public fileprivate(set) var limited: Bool
    public fileprivate(set) var timestamp: Date

    fileprivate init(_ page: ResultPage) {
        items = page.items
        limited = page.limited
        timestamp = page.timestamp
    }
}

@Observable @MainActor
public final class Dashboard {
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let github: any PRSearching
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private var fetch: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var running = false
    @ObservationIgnored private var pendingAnchors: [String: String] = [:]
    @ObservationIgnored private var historyWrites: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var cachedListing: (key: ListingKey, value: PRListing)?
    private static let storageKey = "dashboard.settings.v1"

    public private(set) var settings: Preferences {
        didSet {
            if let data = try? JSONEncoder().encode(settings) {
                defaults.set(data, forKey: Self.storageKey)
            }
        }
    }
    private var snapshots: [UUID: Snapshot] = [:]
    private var histories: [UUID: ChangeHistory] = [:]
    public var changes: [String: [PRChange]] { settings.selectedID.flatMap { histories[$0]?.changes } ?? [:] }
    public var result: Snapshot? { settings.selectedID.flatMap { snapshots[$0] } }
    public private(set) var loading = false
    public private(set) var error: String?
    public var recent: [UUID: String] = [:]
    public var selected: Preset? { settings.selected }

    public init(
        defaults: UserDefaults = .standard, github: any PRSearching = GitHub(),
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.defaults = defaults
        self.github = github
        self.sleep = sleep
        let restored = defaults.data(forKey: Self.storageKey).flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) }
        var preferences = restored ?? Preferences()
        preferences.migratePresets()
        if preferences.selected == nil { preferences.selectedID = preferences.presets.first?.id }
        self.settings = preferences
        if restored != preferences, let data = try? JSONEncoder().encode(preferences) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    public func start() {
        guard !running else { return }
        running = true
        refresh()
    }

    public func stop() {
        running = false
        timer?.cancel()
        fetch?.cancel()
        loading = false
        flushAnchors()
        for (id, task) in historyWrites {
            task.cancel()
            if let data = histories[id]?.encoded() {
                defaults.set(data, forKey: ChangeHistory.key(for: id))
            }
        }
        historyWrites.removeAll()
    }

    private struct ListingKey: Equatable {
        let id: UUID?
        let filter: String
        let changesOnly, grouped: Bool
    }

    public func listing(filter: String, changesOnly: Bool) -> PRListing {
        let key = ListingKey(id: settings.selectedID, filter: filter, changesOnly: changesOnly,
                             grouped: settings.groupByRepository)
        // Read observed inputs even on a cache hit so every caller tracks the same dependencies.
        let rows = result?.items ?? []
        let pending = changesOnly ? changes : [:]
        if let cachedListing, cachedListing.key == key { return cachedListing.value }
        let listing = PRListing(changesOnly ? rows.filter { pending[$0.id] != nil } : rows,
                                filter: filter, groupByRepository: key.grouped)
        cachedListing = (key, listing)
        return listing
    }

    public func choose(_ id: UUID) {
        guard id != settings.selectedID, settings.presets.contains(where: { $0.id == id }) else { return }
        settings.selectedID = id
        reloadSelection()
    }

    public func validationError(_ preset: Preset) -> String? {
        let trimmedName = preset.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return "プリセット名を入力してください。" }
        guard !preset.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "検索条件を入力してください。" }
        guard !settings.presets.contains(where: {
            $0.id != preset.id && $0.name.localizedCaseInsensitiveCompare(trimmedName) == .orderedSame
        }) else { return "同じ名前のプリセットがあります。" }
        return nil
    }

    @discardableResult public func save(_ preset: Preset) -> Bool {
        guard validationError(preset) == nil else { return false }
        var value = preset
        value.name = value.name.trimmingCharacters(in: .whitespacesAndNewlines)
        value.query = value.query.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = settings
        if let index = updated.presets.firstIndex(where: { $0.id == value.id }) {
            if updated.presets[index].query != value.query { clearResults(value.id) }
            updated.presets[index] = value
        } else {
            updated.presets.append(value)
        }
        updated.selectedID = value.id
        settings = updated
        reloadSelection()
        return true
    }

    public func delete(_ id: UUID) {
        guard let index = settings.presets.firstIndex(where: { $0.id == id }) else { return }
        var updated = settings
        updated.presets.remove(at: index)
        let wasSelected = id == updated.selectedID
        if wasSelected {
            updated.selectedID = updated.presets.isEmpty ? nil : updated.presets[min(index, updated.presets.count - 1)].id
        }
        clearResults(id)
        settings = updated
        if wasSelected { reloadSelection() }
    }

    private func clearResults(_ id: UUID) {
        cachedListing = nil
        historyWrites.removeValue(forKey: id)?.cancel()
        snapshots[id] = nil
        histories[id] = nil
        defaults.removeObject(forKey: ChangeHistory.key(for: id))
        recent[id] = nil
        for grouped in [false, true] {
            let key = Self.anchorKey(id, grouped: grouped)
            pendingAnchors[key] = nil
            defaults.removeObject(forKey: key)
        }
    }

    public func markRead(_ rows: [PullRequest], in id: UUID) {
        guard id == settings.selectedID, let result, !changes.isEmpty else { return }
        // An open menu may still refer to a row from before the latest refresh.
        let requested = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let visible = result.items.filter { requested[$0.id] == $0 }
        guard histories[id]?.acknowledge(visible) == true else { return }
        if cachedListing?.key.changesOnly == true { cachedListing = nil }
        scheduleHistoryWrite(for: id)
    }

    private func scheduleHistoryWrite(for id: UUID) {
        historyWrites[id]?.cancel()
        historyWrites[id] = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            guard let history = self?.histories[id] else { return }
            let data = await Task.detached(priority: .utility) { history.encoded() }.value
            // A newer edit, deletion or shutdown can supersede the in-flight encoding.
            guard let self, !Task.isCancelled else { return }
            if let data { self.defaults.set(data, forKey: ChangeHistory.key(for: id)) }
            self.historyWrites[id] = nil
        }
    }

    private func reloadSelection() {
        fetch?.cancel()
        timer?.cancel()
        error = nil
        loading = false
        if running { refresh() }
    }

    public func setInterval(_ interval: RefreshInterval) {
        settings.interval = interval
        schedule()
    }

    public func togglePin() { settings.pinned.toggle() }
    public func toggleQuery() { settings.showsQuery.toggle() }
    public func setGrouping(_ enabled: Bool) { settings.groupByRepository = enabled }

    @discardableResult public func saveRule(_ draft: LabelRule) -> LabelRule? {
        guard settings.ruleError(draft) == nil else { return nil }
        let rule = draft.trimmed
        if let index = settings.labelRules.firstIndex(where: { $0.id == rule.id }) {
            settings.labelRules[index] = rule
        } else {
            settings.labelRules.append(rule)
        }
        return rule
    }

    public func deleteRule(_ id: UUID) {
        settings.labelRules.removeAll { $0.id == id }
    }

    @discardableResult public func moveRule(_ id: UUID, to index: Int) -> Bool {
        var rules = settings.labelRules
        guard rules.indices.contains(index), let source = rules.firstIndex(where: { $0.id == id }) else { return false }
        let rule = rules.remove(at: source)
        rules.insert(rule, at: index)
        settings.labelRules = rules
        return true
    }

    private static func anchorKey(_ id: UUID, grouped: Bool) -> String {
        (grouped ? "anchor.byRepository." : "anchor.") + id.uuidString
    }

    public func anchor(for id: UUID) -> String? {
        let key = Self.anchorKey(id, grouped: settings.groupByRepository)
        return pendingAnchors[key] ?? defaults.string(forKey: key)
    }

    public func remember(_ anchor: String?, for preset: Preset, grouped: Bool? = nil) {
        guard let anchor, settings.presets.contains(where: { $0.id == preset.id && $0.query == preset.query }) else { return }
        pendingAnchors[Self.anchorKey(preset.id, grouped: grouped ?? settings.groupByRepository)] = anchor
    }

    public func flushAnchors() {
        guard !pendingAnchors.isEmpty else { return }
        for (key, anchor) in pendingAnchors { defaults.set(anchor, forKey: key) }
        pendingAnchors.removeAll(keepingCapacity: true)
    }

    public func refresh() {
        guard !loading, let preset = selected else { return }
        timer?.cancel()
        loading = true
        error = nil
        let previous = result?.items
        fetch = Task { [weak self, github] in
            let outcome: Result<ResultPage, Error>
            do { outcome = .success(try await github.search(preset.query)) }
            catch { outcome = .failure(error) }
            let unchanged: Bool
            if case let .success(page) = outcome, let previous, !Task.isCancelled {
                unchanged = await Task.detached { previous == page.items }.value
            } else {
                unchanged = false
            }
            // Even a delayed, non-cooperative request may never replace a newer selection.
            guard !Task.isCancelled, let self, self.selected == preset else { return }
            switch outcome {
            case .success(let result):
                if unchanged, let snapshot = self.snapshots[preset.id] {
                    snapshot.timestamp = result.timestamp
                    if snapshot.limited != result.limited { snapshot.limited = result.limited }
                } else {
                    self.cachedListing = nil
                    if self.histories[preset.id, default: ChangeHistory(for: preset.id, defaults: self.defaults)]
                        .update(result.items) {
                        self.scheduleHistoryWrite(for: preset.id)
                    }
                    self.snapshots[preset.id] = Snapshot(result)
                }
            case .failure(let failure):
                self.error = failure.localizedDescription
            }
            self.loading = false
            self.schedule()
        }
    }

    private func schedule() {
        timer?.cancel()
        let interval = settings.interval
        guard running, !loading, selected != nil, interval != .off else { return }
        timer = Task { [weak self, sleep] in
            do { try await sleep(.seconds(interval.rawValue)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }
}
