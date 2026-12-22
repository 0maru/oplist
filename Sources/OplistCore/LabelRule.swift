import Foundation

/// A local presentation rule. It has no effect on review counts or GitHub permissions.
public struct LabelRule: Codable, Identifiable, Equatable, Sendable {
    public enum Color: String, Codable, CaseIterable, Sendable {
        case blue, green, orange, red, purple, teal
    }

    public let id: UUID
    public var label: String
    public var text: String
    public var color: Color
    public var highlight: Bool
    public var enabled: Bool

    public init(id: UUID = UUID(), label: String = "", text: String = "", color: Color = .blue,
                highlight: Bool = true, enabled: Bool = true) {
        self.id = id
        self.label = label
        self.text = text
        self.color = color
        self.highlight = highlight
        self.enabled = enabled
    }

    var trimmed: LabelRule {
        var copy = self
        copy.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return copy
    }

    func matches(_ name: String) -> Bool {
        label.caseInsensitiveCompare(name.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
    }
}

extension Preferences {
    public func firstRule(for labels: [PRLabel]) -> LabelRule? {
        guard !labels.isEmpty else { return nil }
        return labelRules.first { rule in
            rule.enabled && labels.contains { rule.matches($0.name) }
        }
    }

    public func ruleError(_ draft: LabelRule) -> String? {
        let rule = draft.trimmed
        guard !rule.label.isEmpty else { return "ラベル名を入力してください。" }
        guard !rule.text.isEmpty else { return "バッジの文字を入力してください。" }
        guard rule.label.count <= 200, !rule.label.contains(where: \.isNewline) else {
            return "ラベル名は200文字以内の1行で入力してください。"
        }
        guard rule.text.count <= 40, !rule.text.contains(where: \.isNewline) else {
            return "バッジの文字は40文字以内の1行で入力してください。"
        }
        guard !labelRules.contains(where: { $0.id != rule.id && $0.matches(rule.label) }) else {
            return "このラベルのルールはすでにあります。"
        }
        return nil
    }
}
