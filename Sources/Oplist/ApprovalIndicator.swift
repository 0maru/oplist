import SwiftUI
import OplistCore

struct ApprovalIndicator: View {
    let pr: PullRequest
    let fetchedAt: Date?
    let compact: Bool

    var body: some View {
        IndicatorButton {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                if compact { Text("承認").font(.caption).padding(.trailing, 2) }
                Text("\(pr.approvals)").font(.system(size: 14, weight: pr.approvals > 0 ? .semibold : .regular))
                    .monospacedDigit()
                Text("人").font(.system(size: 11))
            }
            .foregroundStyle(pr.approvals == 0 ? Color.secondary : .primary)
        } details: {
            ApprovalDetails(approvers: pr.approvers, prURL: pr.url, fetchedAt: fetchedAt)
        }
        .accessibilityLabel("承認 \(pr.approvals) 人")
        .accessibilityHint("承認者を表示")
    }
}

struct ApprovalDetails: View {
    let approvers: [Approval]
    let prURL: URL
    let fetchedAt: Date?

    var body: some View {
        IndicatorPanel(fetchedAt: fetchedAt, linkTitle: "GitHubでPRを見る", destination: prURL) {
            Image(systemName: "person.2.fill").foregroundStyle(.secondary)
            Text("承認者").fontWeight(.semibold)
            Text("\(approvers.count)人").font(.caption).foregroundStyle(.secondary).monospacedDigit()
        } content: {
            if approvers.isEmpty {
                Text("まだ承認されていません").foregroundStyle(.secondary).padding(.vertical, 18)
            } else {
                VStack(spacing: 0) {
                    ForEach(approvers.indices, id: \.self) { index in
                        if index > 0 { Divider().padding(.leading, 38) }
                        ApprovalRow(approval: approvers[index])
                    }
                }
            }
        }
        .frame(width: 340)
    }
}

private struct ApprovalRow: View {
    let approval: Approval

    var body: some View {
        if let url = approval.url {
            Link(destination: url) { row }
                .buttonStyle(.plain)
                .help("GitHubで承認レビューを見る")
        } else {
            row
        }
    }

    private var name: some View {
        Text(verbatim: approval.login.map { "@" + $0 } ?? "ユーザー不明")
            .fontWeight(.medium).foregroundStyle(.primary)
    }

    @ViewBuilder private var time: some View {
        if let at = approval.submittedAt {
            let dateStyle: Date.FormatStyle.DateStyle = Calendar.current.isDateInToday(at) ? .omitted : .numeric
            Text(at.formatted(date: dateStyle, time: .shortened))
                .font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                .help("承認日時　\(at.formatted())")
        }
    }

    private var row: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    name.fixedSize()
                    Spacer(minLength: 0)
                    time
                }
                VStack(alignment: .leading, spacing: 3) {
                    name.fixedSize(horizontal: false, vertical: true)
                    time
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if approval.url != nil {
                Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tint)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
