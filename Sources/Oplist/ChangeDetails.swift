import OplistCore
import SwiftUI

struct ChangeDetails: View {
    let number: Int
    let changes: [PRChange]
    let markRead: () -> Void
    let open: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Circle().fill(.blue).frame(width: 8, height: 8)
                Text("前回の確認からの変更").fontWeight(.semibold)
                Spacer()
                Text("#\(String(number))").foregroundStyle(.secondary)
            }
            .padding(.vertical, 12)
            Divider()
            VStack(spacing: 10) {
                ForEach(changes.indices, id: \.self) { index in
                    row(changes[index])
                }
            }
            .padding(.vertical, 13)
            Divider()
            HStack {
                Button("確認済みにする", systemImage: "checkmark.circle", action: markRead)
                Spacer()
                Button(action: open) {
                    HStack(spacing: 4) {
                        Text("GitHubで開く")
                        Image(systemName: "arrow.up.right")
                    }
                }
                .foregroundStyle(.tint)
            }
            .buttonStyle(.plain).font(.system(size: 12)).padding(.vertical, 11)
        }
        .padding(.horizontal, 16).frame(width: 282)
    }

    @ViewBuilder private func row(_ change: PRChange) -> some View {
        switch change {
        case .added:
            line("plus.circle", "この一覧に新しく追加")
        case .approvals(let old, let new):
            if old == new { line("person.2", "承認が更新されました") }
            else { line("person.2", "承認", "\(old)人", "\(new)人") }
        case .requests(let old, let new):
            if old == new { line("paperplane", "レビュー依頼先が変わりました") }
            else { line("paperplane", "レビュー依頼中", "\(old)件", "\(new)件") }
        case .changesRequested(let requested):
            line("exclamationmark.bubble", requested ? "変更依頼が届きました" : "変更依頼が解消されました")
        case .checks(let old, let new):
            line(new.symbol, "CI", old.title, new.title, tint: new.color)
        case .comments(let old, let new):
            line("bubble.left", "コメント", "\(old)件", "\(new)件")
        case .draft(let draft):
            line("doc.text", draft ? "Draftになりました" : "Draftが解除されました")
        case .state(let old, let new):
            line("arrow.triangle.branch", "PR", old, new)
        }
    }

    private func line(_ symbol: String, _ label: String, _ old: String? = nil,
                      _ new: String? = nil, tint: Color = .secondary) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).frame(width: 16).foregroundStyle(tint)
            Text(label)
            Spacer(minLength: 0)
            if let old, let new {
                Text(old).foregroundStyle(.secondary)
                Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                Text(new).fontWeight(.medium)
            }
        }
        .monospacedDigit().accessibilityElement(children: .combine)
    }
}
