import SwiftUI
import OplistCore

struct ApprovalIndicator: View {
    let pr: PullRequest
    let popup: IndicatorPopover
    let model: Dashboard
    let compact: Bool

    private var accessibilityText: String {
        let count = "承認 \(pr.approvals) 人"
        guard let requests = pr.reviewRequests, requests.totalCount > 0 else { return count }
        return "\(count)、レビュー依頼中 \(requests.totalCount) 件"
    }

    var body: some View {
        IndicatorButton(popup: popup, target: .init(pr.id, .approval)) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                if compact { Text("承認").font(.caption).padding(.trailing, 2) }
                Text("\(pr.approvals)").font(.system(size: 14, weight: pr.approvals > 0 ? .semibold : .regular))
                    .monospacedDigit()
                Text("人").font(.system(size: 11))
            }
            .foregroundStyle(pr.approvals == 0 ? Color.secondary : .primary)
        } details: {
            ApprovalDetails(approvers: pr.approvers, requests: pr.reviewRequests, prURL: pr.url,
                            fetchedAt: model.result?.timestamp)
        }
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("承認者とレビュー依頼先を表示")
    }
}

struct ApprovalDetails: View {
    let approvers: [Approval]
    let requests: ReviewRequests?
    let prURL: URL
    let fetchedAt: Date?

    var body: some View {
        IndicatorPanel(fetchedAt: fetchedAt, linkTitle: "GitHubでPRを見る", destination: prURL) {
            Image(systemName: "person.2.fill").foregroundStyle(.secondary)
            Text("承認者").fontWeight(.semibold)
            Text("\(approvers.count)人").font(.caption).foregroundStyle(.secondary).monospacedDigit()
        } content: {
            VStack(spacing: 0) {
                ForEach(approvers.indices, id: \.self) { index in
                    if index > 0 { Divider().padding(.leading, 38) }
                    ApprovalRow(approval: approvers[index])
                }
                if let requests, requests.totalCount > 0 {
                    if !approvers.isEmpty { Divider() }
                    PendingReviews(requests: requests)
                } else if requests == nil {
                    Text("レビュー依頼の状況はGitHubで確認してください")
                        .font(.caption).foregroundStyle(.secondary).padding(.vertical, 12)
                } else if approvers.isEmpty {
                    Text("まだ承認されていません").foregroundStyle(.secondary).padding(.vertical, 18)
                }
            }
        }
        .frame(width: 340)
    }
}

private struct PendingReviews: View {
    let requests: ReviewRequests

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "paperplane.fill").foregroundStyle(.secondary)
            Text("レビュー依頼中").fontWeight(.semibold)
            Text("\(requests.totalCount)件").font(.caption).foregroundStyle(.secondary).monospacedDigit()
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .background(Color.primary.opacity(0.04))
        .accessibilityAddTraits(.isHeader)
        ForEach(requests.reviewers.indices, id: \.self) { index in
            if index > 0 { Divider().padding(.leading, 38) }
            let reviewer = requests.reviewers[index]
            HStack(spacing: 8) {
                Image(systemName: "clock").foregroundStyle(.orange)
                Text(verbatim: reviewer.name.map { "@" + $0 } ?? "依頼先不明")
                    .fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if reviewer.kind == .team { badge("チーム") }
                if reviewer.kind == .bot { badge("Bot") }
                if reviewer.previouslyApproved { badge("再依頼") }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .accessibilityElement(children: .combine)
        }
        if requests.totalCount > requests.reviewers.count {
            Text("残り\(requests.totalCount - requests.reviewers.count)件はGitHubで確認できます")
                .font(.caption).foregroundStyle(.secondary).padding(.vertical, 10)
        }
    }

    private func badge(_ title: String) -> some View {
        Text(title).font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 6).padding(.vertical, 2).background(.quaternary, in: Capsule())
            .fixedSize()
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
