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
        self.rememberPosition = desk.filter.isEmpty
        let stored = desk.dashboard.anchor(for: preset.id)
        _top = State(initialValue: desk.filter.isEmpty && listing.items.contains(where: { $0.id == stored }) ? stored : nil)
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
                .frame(height: 32).padding(.horizontal, 18)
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
            PRRow(pr: pr, compact: compact, byUpdate: byUpdate, grouped: grouped, selected: desk.selectedRow == pr.id) {
                desk.open(pr)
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

private struct PRRow: View {
    let pr: PullRequest
    let compact: Bool
    let byUpdate: Bool
    let grouped: Bool
    let selected: Bool
    let open: () -> Void
    @State private var hovering = false

    @ViewBuilder private var content: some View {
        if compact {
            VStack(alignment: .leading, spacing: 6) {
                description
                HStack(spacing: 12) {
                    approvals
                    checks
                    Spacer()
                    date
                    arrow
                }
            }
        } else {
            HStack(spacing: 0) {
                description
                approvals.frame(width: 78)
                checks.frame(width: 76)
                date.frame(width: 76, alignment: .trailing)
                arrow.frame(width: 28, alignment: .trailing)
            }
        }
    }

    private var tooltip: String {
        "\(pr.title)\n\(pr.repository)  #\(pr.number)\n作成 \(pr.createdAt.formatted())　更新 \(pr.updatedAt.formatted())"
    }

    var body: some View {
        Button(action: open) {
            content
            .padding(.horizontal, 18)
            .padding(.vertical, compact ? 11 : 10)
            .frame(maxWidth: .infinity, minHeight: grouped ? 44 : 61, alignment: .leading)
            .background {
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
            Button("GitHub で開く", systemImage: "arrow.up.right.square", action: open)
            Button("リンクをコピー", systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(pr.url.absoluteString, forType: .string)
            }
        }
    }

    @ViewBuilder private var description: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                if grouped { number }
                Text(pr.title)
                    .font(.system(size: compact ? 13 : 14, weight: .medium))
                    .foregroundStyle(selected || hovering ? Color.accentColor : .primary)
                    .lineLimit(2).multilineTextAlignment(.leading)
            }
            if !grouped || pr.isDraft || pr.state != "OPEN" || pr.changesRequested {
                HStack(spacing: 6) {
                    if !grouped {
                        Text(pr.repository.split(separator: "/").last.map(String.init) ?? pr.repository)
                            .lineLimit(1).truncationMode(.middle)
                        number
                    }
                    if pr.isDraft { badge("Draft", .secondary) }
                    if pr.state == "MERGED" { badge("マージ済み", .purple) }
                    else if pr.state == "CLOSED" { badge("Closed", .red) }
                    else if pr.changesRequested { badge("変更依頼", .orange) }
                }
                .font(.system(size: 12)).foregroundStyle(.secondary)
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

    private var approvals: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            if compact { Text("承認").font(.caption).padding(.trailing, 2) }
            Text("\(pr.approvals)").font(.system(size: 14, weight: pr.approvals > 0 ? .semibold : .regular))
                .monospacedDigit()
            Text("人").font(.system(size: 11))
        }
        .foregroundStyle(pr.approvals == 0 ? Color.secondary : .primary)
        .accessibilityElement(children: .ignore).accessibilityLabel("承認 \(pr.approvals) 人")
    }

    private var checks: some View {
        HStack(spacing: 4) {
            if compact { Text("CI").foregroundStyle(.secondary) }
            Image(systemName: pr.checks.symbol).foregroundStyle(pr.checks.color).font(.system(size: 13))
            Text(pr.checks.title).foregroundStyle(pr.checks == .failed || pr.checks == .error ? Color.red : .primary)
        }
        .font(.system(size: 12)).accessibilityElement(children: .ignore).accessibilityLabel("CI \(pr.checks.title)")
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

private extension CIStatus {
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
