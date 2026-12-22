import SwiftUI
import OplistCore

extension LabelRule.Color {
    var tint: SwiftUI.Color {
        switch self {
        case .blue: .blue
        case .green: .green
        case .orange: .orange
        case .red: .red
        case .purple: .purple
        case .teal: .teal
        }
    }

    var title: String {
        switch self {
        case .blue: "青"
        case .green: "緑"
        case .orange: "オレンジ"
        case .red: "赤"
        case .purple: "紫"
        case .teal: "青緑"
        }
    }
}

struct RuleBadge: View {
    let rule: LabelRule
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "flag.fill").font(.system(size: 10)).foregroundStyle(rule.color.tint)
            Text(verbatim: rule.text).font(.system(size: 11, weight: .semibold)).lineLimit(1)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(rule.color.tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("表示ルール　\(rule.text)")
    }
}

struct RuleHighlight: View {
    let rule: LabelRule?
    var body: some View {
        if let rule, rule.highlight {
            RoundedRectangle(cornerRadius: 7).fill(rule.color.tint.opacity(0.07))
                .overlay(alignment: .leading) {
                    Capsule().fill(rule.color.tint).frame(width: 3).padding(.vertical, 5)
                }
                .accessibilityHidden(true)
        }
    }
}
