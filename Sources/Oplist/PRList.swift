import SwiftUI
import OplistCore

struct PRList: View {
    let desk: Desk
    let preset: Preset
    let listing: PRListing
    private var grouped: Bool { !listing.groups.isEmpty }
    let compact: Bool
    @State private var top: String?
    @State private var contentWidth: CGFloat?
    private let rememberPosition: Bool
    private var byUpdate: Bool { preset.query.contains("sort:updated-") }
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
        let remember = desk.filter.isEmpty && !desk.changesOnly
        self.rememberPosition = remember
        let stored = desk.dashboard.anchor(for: preset.id)
        _top = State(initialValue: remember && listing.items.contains(where: { $0.id == stored }) ? stored : nil)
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
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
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
                .onChange(of: desk.scrollRequest) {
                    if let id = desk.selectedRow { reader.scrollTo(id) }
                }
            }
        }
    }

    private func rows(_ items: [PullRequest]) -> some View {
        ForEach(items) { pr in
            PRRow(pr: pr, fetchedAt: desk.dashboard.result?.timestamp, compact: compact,
                  byUpdate: byUpdate, grouped: grouped, selected: desk.selectedRow == pr.id,
                  rule: desk.dashboard.settings.firstRule(for: pr.labels), separateBadge: (contentWidth ?? 0) >= 760,
                  changes: desk.dashboard.changes[pr.id] ?? []) {
                desk.dashboard.markRead([pr], in: preset.id)
            } open: {
                desk.open(pr, in: preset.id)
            }.id(pr.id)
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
        .frame(height: 34).padding(.horizontal, 18)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) { Color(nsColor: .separatorColor).opacity(0.5).frame(height: 0.5) }
        .help(group.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(group.id)　\(group.items.count) 件")
        .accessibilityAddTraits(.isHeader)
    }
}

// Place indicators above the row button so a click never opens the PR underneath.
private struct IndicatorAnchor: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

private struct PRRow: View {
    let pr: PullRequest
    let fetchedAt: Date?
    let compact: Bool
    let byUpdate: Bool
    let grouped: Bool
    let selected: Bool
    let rule: LabelRule?
    let separateBadge: Bool
    let changes: [PRChange]
    let markRead: () -> Void
    let open: () -> Void
    @State private var hovering = false

    @ViewBuilder private var content: some View {
        if compact {
            VStack(alignment: .leading, spacing: 6) {
                description
                HStack(spacing: 12) {
                    indicators
                    Spacer()
                    date
                    arrow
                }
            }
        } else {
            HStack(spacing: 0) {
                description
                if separateBadge, let rule {
                    RuleBadge(rule: rule).frame(maxWidth: 156, alignment: .trailing)
                        .padding(.leading, 6).layoutPriority(1)
                }
                indicators
                date.frame(width: 76, alignment: .trailing)
                arrow.frame(width: 28, alignment: .trailing)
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
        Button(action: open) {
            content
            .padding(.leading, 31).padding(.trailing, 18)
            .padding(.vertical, compact ? 11 : 10)
            .frame(maxWidth: .infinity, minHeight: grouped ? 44 : 61, alignment: .leading)
            .background {
                RuleHighlight(rule: rule).padding(.horizontal, 6).padding(.vertical, 2)
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(hovering ? 0.055 : 0))
                    .padding(.horizontal, 6).padding(.vertical, 2)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(nsColor: .separatorColor).opacity(0.7))
                    .frame(height: 0.5).padding(.horizontal, 17)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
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
        .overlayPreferenceValue(IndicatorAnchor.self) { anchor in
            if let anchor {
                GeometryReader { proxy in
                    let rect = proxy[anchor]
                    HStack(spacing: indicatorSpacing) {
                        ApprovalIndicator(pr: pr, fetchedAt: fetchedAt, compact: compact)
                            .frame(width: approvalWidth)
                            .environment(\.openURL, OpenURLAction { url in
                                guard url == pr.url else { return .systemAction }
                                open()
                                return .handled
                            })
                        CIIndicator(pr: pr, fetchedAt: fetchedAt, compact: compact)
                    }
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                }
            }
        }
        .overlay(alignment: .topLeading) {
            if !changes.isEmpty {
                IndicatorButton {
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
        Color.clear.frame(width: approvalWidth + indicatorSpacing + (compact ? 82 : 76), height: 24)
            .anchorPreference(key: IndicatorAnchor.self, value: .bounds) { $0 }
            .accessibilityHidden(true)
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
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
                .overlay { Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 0.5) }
            Text(verbatim: label.name)
                .font(.system(size: 11, weight: .medium)).foregroundStyle(.primary)
                .lineLimit(1).truncationMode(.middle)
        }
        .padding(.horizontal, 7).padding(.vertical, 2)
        .background(color.opacity(0.14), in: Capsule())
        .overlay { Capsule().strokeBorder(color.opacity(0.4), lineWidth: 0.75) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ラベル \(label.name)")
    }
}

/// Wrap complete badges below the title within the space left by the status columns.
private struct MetadataFlow: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        var result: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            if size.width > width {
                size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            }
            if x > 0 && x + size.width > width {
                x = 0
                y += lineHeight + 4
                lineHeight = 0
            }
            result.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + 6
            lineHeight = max(lineHeight, size.height)
        }
        return result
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
