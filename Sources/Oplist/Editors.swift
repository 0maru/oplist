import SwiftUI
import OplistCore

struct PresetEditor: View {
    let desk: Desk
    @State private var draft: Preset
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool

    init(desk: Desk, preset: Preset) {
        self.desk = desk
        _draft = State(initialValue: preset)
    }

    private var existing: Bool { desk.dashboard.settings.presets.contains { $0.id == draft.id } }
    private var validation: String? { desk.dashboard.validationError(draft) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(existing ? "プリセットを編集" : "プリセットを追加").font(.title2.bold())
            VStack(alignment: .leading, spacing: 7) {
                Text("プリセット名").fontWeight(.medium)
                TextField("例　レビュー待ち", text: $draft.name)
                    .accessibilityLabel("プリセット名").focused($nameFocused).textFieldStyle(.roundedBorder)
                    .controlSize(.large)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("GitHub の検索条件").fontWeight(.medium)
                TextField("is:pr author:@me state:open", text: $draft.query, axis: .vertical)
                    .font(.system(.body, design: .monospaced)).lineLimit(3...7)
                    .textFieldStyle(.plain).padding(10)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary))
                    .autocorrectionDisabled().accessibilityLabel("GitHub の検索条件")
                Text("検索式と並び順をそのまま使い、結果のうちPRだけを表示します。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                if let validation, !draft.name.isEmpty {
                    Text(validation).font(.caption).foregroundStyle(.red)
                }
                Spacer()
                Button("キャンセル", role: .cancel, action: { dismiss() }).keyboardShortcut(.cancelAction)
                Button(existing ? "保存" : "追加") {
                    if desk.dashboard.save(draft) {
                        desk.endFind()
                        dismiss()
                    }
                }.disabled(validation != nil).keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
        .padding(24).frame(width: 480)
        .onAppear { nameFocused = true }
    }
}

struct SettingsView: View {
    let desk: Desk
    @State private var copied = false
    @State private var showingRules = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Oplist の設定").font(.title2.bold())
            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 13) {
                GridRow {
                    Text("表示・非表示")
                    HStack(spacing: 8) {
                        Button(action: desk.hotkey.record) {
                            Text(desk.hotkey.recording ? "キーを押してください…" :
                                    (desk.hotkey.value == .off ? "クリックして入力" : desk.hotkey.value.rawValue))
                                .font(.system(size: 13, weight: .medium))
                                .frame(width: 168, height: 27)
                                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7)
                                    .strokeBorder(desk.hotkey.recording ? Color.accentColor : .secondary.opacity(0.3),
                                                  lineWidth: desk.hotkey.recording ? 2 : 1))
                        }
                        .buttonStyle(.plain).help("クリックしてショートカットを入力")
                        .accessibilityLabel("呼び出しキーを入力　\(desk.hotkey.value.rawValue)")
                        Button("解除", systemImage: "xmark.circle.fill") { desk.hotkey.change(.off) }
                            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
                            .help("ショートカットを解除")
                        Button("初期値", systemImage: "arrow.counterclockwise") { desk.hotkey.change(.standard) }
                            .labelStyle(.iconOnly).buttonStyle(.plain).help("⌃⌥P に戻す")
                    }
                }
                GridRow {
                    Text("自動更新")
                    Picker("自動更新", selection: Binding(get: { desk.dashboard.settings.interval },
                                                     set: { desk.dashboard.setInterval($0) })) {
                        ForEach(RefreshInterval.allCases, id: \.rawValue) { value in Text(value.label).tag(value) }
                    }.labelsHidden().frame(width: 170)
                }
                GridRow {
                    Text("一覧")
                    Toggle("リポジトリ別に表示", isOn: Binding(get: { desk.dashboard.settings.groupByRepository },
                                                          set: { desk.dashboard.setGrouping($0) }))
                }
                GridRow {
                    Text("ラベル")
                    HStack {
                        Button("表示ルールを編集…") {
                            desk.hotkey.stopRecording()
                            showingRules = true
                        }
                        Text("\(desk.dashboard.settings.labelRules.filter(\.enabled).count) 件有効")
                            .foregroundStyle(.secondary).font(.caption)
                    }
                }
                GridRow {
                    Text("ウインドウ")
                    Toggle("最前面に固定", isOn: Binding(get: { desk.dashboard.settings.pinned },
                                                   set: { _ in desk.dashboard.togglePin() }))
                }
            }
            if let hint = desk.hotkey.hint {
                Text(hint).font(.callout).foregroundStyle(.orange)
            } else if let error = desk.hotkey.error {
                Text(error).font(.callout).foregroundStyle(.red)
            } else {
                Text(desk.hotkey.recording ? "Esc でキャンセル、Delete で解除します。" : "呼び出しキーの欄をクリックすると、好きなキーの組み合わせを入力できます。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            VStack(spacing: 7) {
                shortcut("プリセットを切り替える", "⌘1〜9")
                shortcut("一覧を絞り込む", "⌘F")
                shortcut("PRを選択してGitHubで開く", "↑ ↓  /  Return")
                shortcut("絞り込みを閉じる・ウインドウを隠す", "Esc")
                shortcut("今すぐ更新", "⌘R")
            }
            Text("閉じてもバックグラウンドで動作します。終了するには ⌘Q を押します。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(copied ? "コピーしました" : "MCP 接続設定をコピー") {
                    LocalMCP.copyConfiguration()
                    copied = true
                }.help("このアプリを起動する MCP クライアント向けの JSON 設定をコピー")
                Spacer()
                Button("完了") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
        .padding(24).frame(width: 430)
        .sheet(isPresented: $showingRules) { LabelRulesView(model: desk.dashboard) }
        .onDisappear { desk.hotkey.stopRecording() }
        .onExitCommand { dismiss() }
    }

    private func shortcut(_ label: String, _ keys: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(keys).fontWeight(.medium).foregroundStyle(.secondary)
        }.font(.callout)
    }
}
