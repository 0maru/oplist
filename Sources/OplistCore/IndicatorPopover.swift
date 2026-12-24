import Observation

/// One delay and one open panel for the whole list.
@MainActor @Observable
package final class IndicatorPopover {
    package struct Target: Equatable, Sendable {
        package enum Kind: Sendable { case approval, ci, changes }
        package let id: String
        package let kind: Kind

        package init(_ id: String, _ kind: Kind) {
            self.id = id
            self.kind = kind
        }
    }

    package private(set) var presented: Target?
    @ObservationIgnored private var hovered: Target?
    @ObservationIgnored private var overDetails = false
    @ObservationIgnored private var pinned = false
    @ObservationIgnored private var transition: Task<Void, Never>?
    private let sleep: @Sendable (Duration) async throws -> Void

    package init(sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.sleep = sleep
    }

    package func hover(_ target: Target, inside: Bool) {
        guard inside || hovered == target else { return }
        hovered = inside ? target : nil
        schedule()
    }

    package func hoverDetails(_ target: Target, inside: Bool) {
        guard presented == target else { return }
        overDetails = inside
        schedule()
    }

    package func pin(_ target: Target) {
        transition?.cancel()
        pinned = true
        overDetails = false
        presented = target
    }

    package func dismiss(_ target: Target) {
        guard presented == target else { return }
        if hovered == target { hovered = nil }
        pinned = false
        overDetails = false
        presented = nil
        schedule()
    }

    package func remove(_ target: Target) {
        if hovered == target { hover(target, inside: false) }
        dismiss(target)
    }

    private func schedule() {
        transition?.cancel()
        guard !pinned, !overDetails, hovered != presented else { return }
        // Allow the pointer to cross the gap between an indicator and its links.
        let target = hovered
        transition = Task { [weak self, sleep] in
            do { try await sleep(target == nil ? .milliseconds(450) : .milliseconds(280)) }
            catch { return }
            guard !Task.isCancelled else { return }
            self?.presented = target
        }
    }
}
