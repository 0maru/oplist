import SwiftUI
import OplistCore

struct PRList: View {
    let desk: Desk
    let preset: Preset
    let listing: PRListing
    private var grouped: Bool { !listing.groups.isEmpty }
    private var headerHeight: CGFloat { grouped ? 34 : 0 }
    let compact: Bool
    @State private var top: String?
    @State private var contentWidth: CGFloat?
    @State private var popup = IndicatorPopover()
    private let rememberPosition: Bool
    private let byUpdate: Bool
    private var arrow: String? {
        let field = byUpdate ? "updated" : "created"
        if preset.query.contains("sort:\(field)-desc") { return "arrow.down" }
        if preset.query.contains("sort:\(field)-asc") { return "arrow.up" }
        return nil
    }

    init(desk: Desk, preset: Preset, listing: PRListing, compact: Bool) {
        self.desk = desk
        self.preset = preset
        self.listing = listing
        self.compact = compact
        self.byUpdate = preset.query.contains("sort:updated-")
        let remember = desk.filter.isEmpty && !desk.changesOnly
        self.rememberPosition = remember
        let stored = remember ? desk.dashboard.anchor(for: preset.id) : nil
        _top = State(initialValue: stored.flatMap { listing.contains($0) ? $0 : nil })
    }

    var body: some View {
        VStack(spacing: 0) {
            if !compact {
                HStack(spacing: 0) {
                    Text("プルリクエスト").frame(maxWidth: .infinity, alignment: .leading)
                    Text("Approve").frame(width: 78)
                    Text("CI").frame(width: 76)
                    HStack(spacing: 3) {
                        Text(byUpdate ? "更新" : "作成")
                        if let arrow {
                            Image(systemName: arrow).font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }.frame(width: 76, alignment: .trailing)
                    Color.clear.frame(width: 28)
                }
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                .frame(height: 32).padding(.leading, 31).padding(.trailing, 18)
                .frame(width: contentWidth).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .clipped()
                Divider()
            }
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: -headerHeight, pinnedViews: [.sectionHeaders]) {
                        if grouped {
                            ForEach(listing.groups) { group in
                                Section {
                                    rows(group.items)
                                } header: {
                                    repositoryHeader(group)
                                }
                            }
                        } else {
                            rows(listing.items)
                        }
                    }
                    .scrollTargetLayout()
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width in
                        if width > 0 { contentWidth = width }
                    }
                }
                .scrollPosition(id: $top, anchor: .top)
                .onChange(of: top) {
                    if rememberPosition { desk.dashboard.remember(top, for: preset, grouped: grouped) }
                }
                .onScrollPhaseChange { _, phase in
                    if phase == .idle { desk.dashboard.flushAnchors() }
                }
                .onDisappear { desk.dashboard.flushAnchors() }
                .onChange(of: desk.filter) {
                    let stored = rememberPosition ? desk.dashboard.anchor(for: preset.id) : nil
                    let first = stored.flatMap { listing.contains($0) ? $0 : nil } ?? listing.items.first?.id
                    if let first { reader.scrollTo(first, anchor: .top) }
                }
                .onChange(of: desk.scrollRequest) {
                    if let id = desk.selectedRow { reader.scrollTo(id) }
                }
            }
        }
    }

    private func rows(_ items: [PullRequest]) -> some View {
        let beforeHeader = items.last?.id == listing.items.last?.id ? nil : items.last?.id
        return ForEach(items) { pr in
            PRRow(pr: pr, desk: desk, presetID: preset.id, popup: popup, compact: compact,
                  byUpdate: byUpdate, grouped: grouped, selected: desk.selectedRow == pr.id,
                  rule: desk.dashboard.settings.firstRule(for: pr.labels), separateBadge: (contentWidth ?? 0) >= 760,
                  changes: desk.dashboard.changes[pr.id] ?? [])
                .equatable()
                // Include the pinned header in the scroll target. Negative stack spacing
                // cancels this inset between rows, except where the next header belongs.
                .padding(.top, headerHeight)
                .padding(.bottom, pr.id == beforeHeader ? headerHeight : 0)
                .id(pr.id)
        }
    }

    private func repositoryHeader(_ group: PRListing.Group) -> some View {
        let parts = group.id.split(separator: "/", maxSplits: 1)
        return HStack(spacing: 7) {
            Image(systemName: "book.closed").font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            HStack(spacing: 3) {
                if parts.count == 2 {
                    Text("\(parts[0]) /").foregroundStyle(.secondary).truncationMode(.middle)
                }
                Text(String(parts.last ?? "")).fontWeight(.semibold).layoutPriority(1).truncationMode(.middle)
            }
            .font(.system(size: 13)).lineLimit(1)
            Text("\(group.items.count)").font(.system(size: 11, weight: .medium)).monospacedDigit()
                .foregroundStyle(.secondary).padding(.horizontal, 6).padding(.vertical, 1)
                .background(.quaternary, in: Capsule()).fixedSize()
            Spacer(minLength: 0)
        }
        .frame(height: headerHeight).padding(.horizontal, 18)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) { Color(nsColor: .separatorColor).opacity(0.5).frame(height: 0.5) }
        .help(group.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(group.id)　\(group.items.count) 件")
        .accessibilityAddTraits(.isHeader)
    }
}

private struct PRRow: View, Equatable {
    let pr: PullRequest
    let desk: Desk
    let presetID: UUID
    let popup: IndicatorPopover
    let compact: Bool
    let byUpdate: Bool
    let grouped: Bool
    let selected: Bool
    let rule: LabelRule?
    let separateBadge: Bool
    let changes: [PRChange]
    @State private var hovering = false

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.selected == rhs.selected && lhs.compact == rhs.compact && lhs.grouped == rhs.grouped &&
        lhs.byUpdate == rhs.byUpdate && lhs.separateBadge == rhs.separateBadge &&
        lhs.presetID == rhs.presetID && lhs.rule == rhs.rule && lhs.changes == rhs.changes &&
        lhs.desk === rhs.desk && lhs.popup === rhs.popup && lhs.pr == rhs.pr
    }

    private func markRead() { desk.dashboard.markRead([pr], in: presetID) }
    private func open() { desk.open(pr, in: presetID) }

    @ViewBuilder private var content: some View {
        if compact {
            VStack(alignment: .leading, spacing: 6) {
                description.allowsHitTesting(false)
                HStack(spacing: 12) {
                    indicators
                    Spacer()
                    date.allowsHitTesting(false)
                    arrow.allowsHitTesting(false)
                }
            }
        } else {
            HStack(spacing: 0) {
                description.allowsHitTesting(false)
                if separateBadge, let rule {
                    RuleBadge(rule: rule).frame(maxWidth: 156, alignment: .trailing)
                        .padding(.leading, 6).layoutPriority(1).allowsHitTesting(false)
                }
                indicators
                date.frame(width: 76, alignment: .trailing).allowsHitTesting(false)
                arrow.frame(width: 28, alignment: .trailing).allowsHitTesting(false)
            }
        }
    }

    private var tooltip: String {
        var lines = [pr.title, "\(pr.repository)  #\(pr.number)"]
        if let rule { lines.append("表示ルール　\(rule.label) → \(rule.text)") }
        if !pr.labels.isEmpty { lines.append("ラベル　" + pr.labels.map(\.name).joined(separator: "、")) }
        lines.append("作成 \(pr.createdAt.formatted())　更新 \(pr.updatedAt.formatted())")
        return lines.joined(separator: "\n")
    }

    var body: some View {
        content
            .padding(.leading, 31).padding(.trailing, 18)
            .padding(.vertical, compact ? 11 : 10)
            .frame(maxWidth: .infinity, minHeight: grouped ? 44 : 61, alignment: .leading)
            .background {
                RuleHighlight(rule: rule).padding(.horizontal, 6).padding(.vertical, 2)
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(hovering ? 0.055 : 0))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                // The row and its detail buttons are independent hit targets.
                Button(action: open) {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false)
                .accessibilityLabel("GitHubで開く　\(pr.repository) #\(pr.number)　\(pr.title)")
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(nsColor: .separatorColor).opacity(0.7))
                    .frame(height: 0.5).padding(.horizontal, 17)
            }
            .onHover { hovering = $0 }
            .help(tooltip)
            .contextMenu {
                if !changes.isEmpty {
                    Button("確認済みにする", systemImage: "checkmark.circle", action: markRead)
                }
                Button("GitHub で開く", systemImage: "arrow.up.right.square", action: open)
                Button("リンクをコピー", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(pr.url.absoluteString, forType: .string)
                }
            }
            .overlay(alignment: .topLeading) {
                if !changes.isEmpty {
                    IndicatorButton(popup: popup, target: .init(pr.id, .changes)) {
                        Circle().fill(.blue).frame(width: 8, height: 8)
                    } details: {
                        ChangeDetails(number: pr.number, changes: changes, markRead: markRead, open: open)
                    }
                    .frame(width: 20, height: 26).padding(.leading, 10).padding(.top, 7)
                    .accessibilityLabel("前回の確認からの変更 \(changes.count)件、PR #\(pr.number)")
                    .accessibilityHint("変更内容を表示")
                }
            }
    }

    private var description: some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            if grouped { number }
            VStack(alignment: .leading, spacing: 4) {
                Text(pr.title)
                    .font(.system(size: compact ? 13 : 14, weight: .medium))
                    .foregroundStyle(selected || hovering ? Color.accentColor : .primary)
                    .lineLimit(2).multilineTextAlignment(.leading)
                if !grouped || pr.isDraft || pr.state != "OPEN" || pr.changesRequested || !pr.labels.isEmpty {
                    MetadataFlow {
                        if !separateBadge, let rule { RuleBadge(rule: rule) }
                        if !grouped {
                            HStack(spacing: 6) {
                                Text(pr.repository.split(separator: "/").last.map(String.init) ?? pr.repository)
                                    .lineLimit(1).truncationMode(.middle)
                                number
                            }
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        if pr.isDraft { badge("Draft", .secondary) }
                        if pr.state == "MERGED" { badge("マージ済み", .purple) }
                        else if pr.state == "CLOSED" { badge("Closed", .red) }
                        else if pr.changesRequested { badge("変更依頼", .orange) }
                        ForEach(pr.labels) { label in
                            LabelPill(label: label)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var number: some View {
        Text("#\(String(pr.number))").font(.system(size: 12)).monospacedDigit()
            .foregroundStyle(.secondary).fixedSize()
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        Text(text).font(.system(size: 11, weight: .medium)).foregroundStyle(color)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 4)).fixedSize()
    }

    private var approvalWidth: CGFloat { compact ? 70 : 78 }
    private var indicatorSpacing: CGFloat { compact ? 12 : 0 }

    private var indicators: some View {
        HStack(spacing: indicatorSpacing) {
            ApprovalIndicator(pr: pr, popup: popup, model: desk.dashboard, compact: compact)
                .frame(width: approvalWidth)
                .environment(\.openURL, OpenURLAction { url in
                    guard url == pr.url else { return .systemAction }
                    open()
                    return .handled
                })
            CIIndicator(pr: pr, popup: popup, model: desk.dashboard, compact: compact)
                .frame(width: compact ? 82 : 76)
        }
        .frame(height: 24)
    }

    private var date: some View {
        let value = byUpdate ? pr.updatedAt : pr.createdAt
        return HStack(spacing: 4) {
            if compact { Text(byUpdate ? "更新" : "作成") }
            if Calendar.current.isDateInToday(value) {
                Text(value, format: .dateTime.hour().minute())
            } else {
                Text(value, format: .dateTime.month(.twoDigits).day(.twoDigits).locale(Locale(identifier: "en_US")))
            }
        }.font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
    }

    private var arrow: some View {
        Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
            .foregroundStyle(selected || hovering ? Color.accentColor : .secondary.opacity(0.65))
    }
}

private struct LabelPill: View {
    let label: PRLabel

    private var tint: Color {
        guard label.color.count == 6, let rgb = UInt32(label.color, radix: 16) else { return .gray }
        return Color(.sRGB, red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }

    var body: some View {
        let color = tint
        Text(verbatim: label.name)
            .font(.system(size: 11, weight: .medium)).foregroundStyle(.primary)
            .lineLimit(1).truncationMode(.middle)
            .padding(.leading, 17).padding(.trailing, 7).padding(.vertical, 2)
            .background {
                Capsule().fill(color.opacity(0.14)).strokeBorder(color.opacity(0.4), lineWidth: 0.75)
            }
            .overlay(alignment: .leading) {
                Circle().fill(color).strokeBorder(.primary.opacity(0.15), lineWidth: 0.5)
                    .frame(width: 6, height: 6).padding(.leading, 7)
            }
            .accessibilityLabel("ラベル \(label.name)")
    }
}

/// Wrap complete badges below the title within the space left by the status columns.
private struct MetadataFlow: Layout {
    struct Cache {
        let intrinsic: [CGSize]
        var width: CGFloat?
        var frames: [CGRect] = []
        var size: CGSize = .zero
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(intrinsic: subviews.map { $0.sizeThatFits(.unspecified) })
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        layout(width: proposal.width ?? .infinity, subviews: subviews, cache: &cache)
        return cache.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        layout(width: bounds.width, subviews: subviews, cache: &cache)
        for (view, frame) in zip(subviews, cache.frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(frame.size))
        }
    }

    private func layout(width: CGFloat, subviews: Subviews, cache: inout Cache) {
        guard cache.width != width else { return }
        cache.width = width
        cache.frames.removeAll(keepingCapacity: true)
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, maxX: CGFloat = 0
        for (view, ideal) in zip(subviews, cache.intrinsic) {
            let size = ideal.width > width ? view.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
            if x > 0 && x + size.width > width {
                x = 0
                y += lineHeight + 4
                lineHeight = 0
            }
            cache.frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            maxX = max(maxX, x + size.width)
            x += size.width + 6
            lineHeight = max(lineHeight, size.height)
        }
        cache.size = CGSize(width: maxX, height: y + lineHeight)
    }
}

extension CIStatus {
    var title: String {
        switch self {
        case .success: "成功"
        case .failed, .error: "失敗"
        case .pending: "実行中"
        case .expected: "待機中"
        case .none: "なし"
        case .unknown: "不明"
        }
    }
    var color: Color {
        switch self {
        case .success: .green
        case .failed, .error: .red
        case .pending, .expected: .orange
        case .none, .unknown: .secondary
        }
    }
    var symbol: String {
        switch self {
        case .success: "checkmark.circle.fill"
        case .failed, .error: "xmark.circle.fill"
        case .pending, .expected: "clock"
        case .none: "minus.circle"
        case .unknown: "questionmark.circle"
        }
    }
}
