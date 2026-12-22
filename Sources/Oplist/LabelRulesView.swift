import SwiftUI
import OplistCore

struct LabelRulesView: View {
    let model: Dashboard
    @Environment(\.dismiss) private var dismiss
    @State private var draft: LabelRule?
    @State private var deleting: LabelRule?
    private var rules: [LabelRule] { model.settings.labelRules }

    var body: some View {
        // Keep the sheet's window and bounds stable when switching to the editor.
        VStack(spacing: 0) {
            if let draft {
                RuleEditor(model: model, rule: draft) { self.draft = nil }
            } else {
                ruleList
            }
        }
        .padding(22).frame(width: 548, height: 384)
        .alert("「\(deleting?.label ?? "")」のルールを削除しますか？", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { rule in
            Button("キャンセル", role: .cancel) {}
            Button("削除", role: .destructive) { model.deleteRule(rule.id) }
        } message: { _ in Text("GitHub のラベルはそのまま残ります。") }
    }

    private var ruleList: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("ラベルの表示ルール").font(.title2.bold())
                Spacer()
                Button("ルールを追加", systemImage: "plus") { draft = LabelRule() }
            }
            Text("全プリセットで、上から最初に一致した有効なルールを表示します。")
                .font(.callout).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(rules.enumerated()), id: \.element.id) { index, rule in
                        if index > 0 { Divider().padding(.horizontal, 10) }
                        ruleRow(rule, index: index)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                if rules.isEmpty {
                    ContentUnavailableView("ルールがありません", systemImage: "tag",
                        description: Text("ラベル名を指定して、PRに色とバッジを付けられます。"))
                }
            }
            HStack {
                Text("このMacの一覧表示だけに反映されます。")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("完了", action: { dismiss() }).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .onExitCommand { dismiss() }
    }

    private func ruleRow(_ rule: LabelRule, index: Int) -> some View {
        HStack(spacing: 10) {
            Toggle("「\(rule.label)」を有効にする", isOn: Binding(get: { rule.enabled }, set: { enabled in
                var copy = rule
                copy.enabled = enabled
                model.saveRule(copy)
            })).labelsHidden().toggleStyle(.switch).controlSize(.small)
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: rule.label).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                RuleBadge(rule: rule)
            }
            .opacity(rule.enabled ? 1 : 0.55)
            .help("\(rule.label) → \(rule.text)")
            Spacer(minLength: 0)
            Button("優先度を上げる", systemImage: "chevron.up") { model.moveRule(rule.id, to: index - 1) }
                .disabled(index == 0).help("優先度を上げる")
            Button("優先度を下げる", systemImage: "chevron.down") { model.moveRule(rule.id, to: index + 1) }
                .disabled(index == rules.count - 1).help("優先度を下げる")
            Divider().frame(height: 16)
            Button("編集", systemImage: "pencil") { draft = rule }.help("ルールを編集")
            Button("削除", systemImage: "trash") { deleting = rule }.help("ルールを削除")
        }
        .buttonStyle(.borderless).labelStyle(.iconOnly)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background { RuleHighlight(rule: rule.enabled ? rule : nil).padding(.vertical, 2) }
        .padding(.horizontal, 5)
    }
}

private struct RuleEditor: View {
    let model: Dashboard
    let close: () -> Void
    @State private var rule: LabelRule
    @FocusState private var labelFocused: Bool

    init(model: Dashboard, rule: LabelRule, close: @escaping () -> Void) {
        self.model = model
        self.close = close
        _rule = State(initialValue: rule)
    }

    private var existing: Bool { model.settings.labelRules.contains { $0.id == rule.id } }
    private var error: String? { model.settings.ruleError(rule) }
    private var suggestions: [String] {
        let names = (model.result?.items ?? []).flatMap { $0.labels.map(\.name) }
        return Set(names).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(existing ? "表示ルールを編集" : "表示ルールを追加").font(.title2.bold())
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 13) {
                GridRow {
                    Text("ラベル名")
                    HStack {
                        TextField("GitHub のラベル名", text: $rule.label)
                            .accessibilityLabel("ラベル名").focused($labelFocused)
                        let names = suggestions
                        if !names.isEmpty {
                            Menu("一覧から選択") {
                                ForEach(names, id: \.self) { name in
                                    Button { rule.label = name } label: { Text(verbatim: name) }
                                }
                            }.fixedSize()
                        }
                    }
                }
                GridRow {
                    Text("バッジの文字")
                    TextField("例　要確認", text: $rule.text).accessibilityLabel("バッジの文字")
                }
                GridRow {
                    Text("色")
                    HStack(spacing: 9) {
                        ForEach(LabelRule.Color.allCases, id: \.self) { color in
                            Button { rule.color = color } label: {
                                Circle().fill(color.tint).frame(width: 19, height: 19)
                                    .padding(3)
                                    .overlay { Circle().strokeBorder(rule.color == color ? Color.primary : .clear, lineWidth: 1.5) }
                            }
                            .buttonStyle(.plain).help(color.title).accessibilityLabel(color.title)
                            .accessibilityAddTraits(rule.color == color ? .isSelected : [])
                        }
                    }
                }
                GridRow {
                    Text("装飾")
                    Toggle("行の背景と左端にも色を付ける", isOn: $rule.highlight)
                }
            }
            .textFieldStyle(.roundedBorder).autocorrectionDisabled()
            HStack {
                Text("PRタイトル").lineLimit(1)
                Spacer()
                RuleBadge(rule: preview).frame(maxWidth: 270, alignment: .trailing)
            }
            .padding(.horizontal, 14).frame(height: 50)
            .background { RuleHighlight(rule: preview) }
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
            Text("大文字・小文字を区別せず、ラベル名全体で照合します。")
                .font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack {
                if let error, !rule.label.isEmpty && !rule.text.isEmpty {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                Spacer()
                Button("キャンセル", role: .cancel, action: close).keyboardShortcut(.cancelAction)
                Button(existing ? "保存" : "追加") {
                    if model.saveRule(rule) != nil { close() }
                }
                .disabled(error != nil).keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
        .task {
            await Task.yield()
            if !Task.isCancelled { labelFocused = rule.label.isEmpty }
        }
    }

    private var preview: LabelRule {
        var value = rule
        if value.text.isEmpty { value.text = "バッジ" }
        return value
    }
}
