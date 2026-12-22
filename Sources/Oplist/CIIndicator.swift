import SwiftUI
import OplistCore

struct CIIndicator: View {
    let pr: PullRequest
    let fetchedAt: Date?
    let compact: Bool
    @State private var popup = CIPopover()

    var body: some View {
        Button {
            popup.pin()
        } label: {
            HStack(spacing: 4) {
                if compact { Text("CI").foregroundStyle(.secondary) }
                Image(systemName: pr.checks.symbol).foregroundStyle(pr.checks.color).font(.system(size: 13))
                Text(pr.checks.title).foregroundStyle(pr.checks == .failed || pr.checks == .error ? Color.red : .primary)
            }
            .font(.system(size: 12))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.primary.opacity(popup.overIndicator || popup.isPresented ? 0.08 : 0),
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .accessibilityLabel("CI \(pr.checks.title)")
        .accessibilityHint("チェックの詳細を表示")
        .onHover { popup.overIndicator = $0 }
        .task(id: popup.pending) {
            guard let transition = popup.pending else { return }
            do { try await Task.sleep(for: transition.delay) }
            catch { return }
            popup.apply(transition)
        }
        .popover(isPresented: $popup.isPresented, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
            CIDetails(report: pr.ci, checksURL: pr.checksURL, fetchedAt: fetchedAt)
                .contentShape(Rectangle())
                .onHover { popup.overDetails = $0 }
                .onExitCommand { popup.isPresented = false }
        }
        .onDisappear { popup.isPresented = false }
    }
}

struct CIDetails: View {
    let report: CIReport
    let checksURL: URL
    let fetchedAt: Date?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: report.status.symbol).foregroundStyle(report.status.color)
                Text("CI  \(report.status.title)").fontWeight(.semibold)
                if report.totalCount > 0 {
                    Text(report.totalCount > report.checks.count
                         ? "\(report.checks.count) / \(report.totalCount) 件を表示" : "全\(report.totalCount)件")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                if let fetchedAt {
                    let dateStyle: Date.FormatStyle.DateStyle = Calendar.current.isDateInToday(fetchedAt) ? .omitted : .numeric
                    Text("\(fetchedAt.formatted(date: dateStyle, time: .standard)) 取得")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        .help(fetchedAt.formatted())
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            Divider()
            if report.checks.isEmpty {
                Text(report.status == .none ? "このPRにチェックはありません" : "チェックの内訳はGitHubで確認してください")
                    .foregroundStyle(.secondary).padding(.vertical, 18)
            } else {
                ViewThatFits(in: .vertical) {
                    rows.fixedSize(horizontal: false, vertical: true)
                    ScrollView { rows }
                }
                .frame(maxHeight: 310)
            }
            Divider()
            HStack {
                Text("⌘R で更新").foregroundStyle(.secondary)
                Spacer()
                Link(destination: checksURL) {
                    HStack(spacing: 4) {
                        Text("GitHubですべてのチェックを見る")
                        Image(systemName: "arrow.up.right")
                    }
                }
                .buttonStyle(.plain).foregroundStyle(.tint)
                .help(checksURL.absoluteString)
            }
            .font(.system(size: 12)).padding(.horizontal, 16).padding(.vertical, 11)
        }
        .frame(width: 400)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(report.checks) { check in
                if check.id != report.checks.first?.id { Divider().padding(.leading, 38) }
                CICheckRow(check: check)
                    .padding(.horizontal, 16).padding(.vertical, 9)
            }
        }
    }
}

private struct CICheckRow: View {
    let check: CICheck

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            job
            if let summary = check.summary {
                Text(verbatim: summary).font(.system(size: 12)).foregroundStyle(.secondary)
                    .lineLimit(3).padding(.leading, 22)
                    .help(summary)
            }
        }
    }

    private var job: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: check.phase.symbol).foregroundStyle(check.phase.color).frame(width: 14)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: check.name).fontWeight(.medium).lineLimit(2).truncationMode(.middle)
                if let workflow = check.workflow, workflow != check.name {
                    Text(verbatim: workflow).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help([check.workflow, check.name].compactMap { $0 }.joined(separator: " / "))
            Text(check.phase.label).font(.system(size: 12)).fixedSize()
            if let url = check.url {
                Link(destination: url) {
                    HStack(spacing: 3) {
                        Text(url.host == "github.com" ? (check.hasJobLog ? "ログ" : "詳細") : url.host ?? "詳細")
                            .lineLimit(1).truncationMode(.middle)
                        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(.tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain).foregroundStyle(.tint)
                .frame(maxWidth: url.host == "github.com" ? 54 : 115, alignment: .trailing)
                .help(url.absoluteString)
            }
        }
    }
}

private extension CICheck.Phase {
    var label: String {
        switch self {
        case .failed, .error: "失敗"
        case .timedOut: "タイムアウト"
        case .startupFailure: "起動失敗"
        case .actionRequired: "要対応"
        case .running, .pending: "実行中"
        case .queued, .requested: "順番待ち"
        case .waiting, .expected: "待機中"
        case .cancelled: "キャンセル"
        case .stale: "期限切れ"
        case .success: "成功"
        case .skipped: "スキップ"
        case .neutral: "判定なし"
        case .unknown: "不明"
        }
    }

    var status: CIStatus {
        switch self {
        case .failed, .error, .timedOut, .startupFailure, .actionRequired: .failed
        case .running, .pending, .queued, .requested, .waiting, .expected: .pending
        case .success: .success
        case .cancelled, .stale, .skipped, .neutral: .none
        case .unknown: .unknown
        }
    }

    var color: Color { status.color }
    var symbol: String { status.symbol }
}
