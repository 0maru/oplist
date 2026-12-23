import SwiftUI
import OplistCore

struct DashboardView: View {
    @Bindable var desk: Desk
    @FocusState private var findFocused: Bool
    private var model: Dashboard { desk.dashboard }

    var body: some View {
        GeometryReader { geo in
            let compact = geo.size.width < 580
            VStack(spacing: 0) {
                header(width: geo.size.width)
                Divider()
                if model.settings.showsQuery, let preset = model.selected {
                    HStack(spacing: 10) {
                        Text(preset.query)
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled).lineLimit(4).help(preset.query)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 10)
                        Button { desk.editing = preset } label: {
                            Text("編集").font(.system(size: 12, weight: .medium)).barTarget(height: 38)
                        }
                        .buttonStyle(.plain).modifier(BarControlFeedback(inset: 2, color: .accentColor))
                        .help("検索条件を編集　⌘E")
                    }
                    .padding(.leading, 16).padding(.trailing, 4)
                    .background(.quaternary.opacity(0.5))
                    Divider()
                }
                if desk.find { findBar; Divider() }
                if let message = model.error, model.result != nil {
                    notice(message: "前回の結果を表示中　" + message, icon: "exclamationmark.triangle")
                }
                if let error = desk.hotkey.error {
                    notice(message: error, icon: "keyboard", action: { desk.showingSettings = true })
                }
                if model.result?.limited == true {
                    notice(message: "検索上限に達しました。先頭1,000件の検索結果からPRを表示しています。", icon: "info.circle")
                }
                mainList(compact: compact)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                footer(compact: compact)
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .sheet(item: $desk.editing) { preset in
            PresetEditor(desk: desk, preset: preset)
        }
        .sheet(isPresented: $desk.showingSettings) { SettingsView(desk: desk) }
        .sheet(isPresented: $desk.showingLabelRules) { LabelRulesView(model: model) }
        .alert("「\(desk.deleting?.name ?? "")」を削除しますか？", isPresented: Binding(
            get: { desk.deleting != nil }, set: { if !$0 { desk.deleting = nil } }
        ), presenting: desk.deleting) { preset in
            Button("キャンセル", role: .cancel) {}
            Button("削除", role: .destructive) {
                desk.endFind()
                model.delete(preset.id)
            }
        } message: { _ in Text("このMacからプリセットを削除します。GitHub のPRには影響しません。") }
        .alert("ブラウザを開けませんでした", isPresented: $desk.openError) {
            Button("OK", role: .cancel) {}
        }
        .onChange(of: model.settings.pinned) { desk.setLevel() }
        .onChange(of: model.settings.selectedID) { desk.changesOnly = false }
        .onChange(of: model.changes.isEmpty) {
            if model.changes.isEmpty { desk.changesOnly = false }
        }
    }

    private func header(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            if width > 685 {
                Text("Oplist").font(.system(size: 15, weight: .semibold))
                    .padding(.trailing, 14).fixedSize()
            }
            presetControl
            Spacer(minLength: 14)
            toolbarActions(width: width).fixedSize()
        }
        .frame(height: 54)
        .padding(.leading, 88).padding(.trailing, 4)
        .background(Color(nsColor: .windowBackgroundColor).gesture(WindowDragGesture()))
    }

    private var presetControl: some View {
        Group {
            if let active = model.selected {
                Menu {
                    ForEach(Array(model.settings.presets.enumerated()), id: \.element.id) { index, preset in
                        Button {
                            desk.choose(preset.id)
                        } label: {
                            let label = preset.name + (index < 9 ? "     ⌘\(index + 1)" : "")
                            if active.id == preset.id { Label(label, systemImage: "checkmark") }
                            else { Text(label) }
                        }
                    }
                    Divider()
                    presetActions
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "line.3.horizontal.decrease").foregroundStyle(Color.accentColor)
                        Text(active.name).lineLimit(1).fontWeight(.medium)
                        if let count = model.result?.items.count {
                            Text("\(count)").font(.system(size: 11, weight: .medium)).monospacedDigit()
                                .foregroundStyle(.secondary).padding(.horizontal, 6).padding(.vertical, 2)
                                .background(.quaternary, in: Capsule()).fixedSize()
                        }
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10).barTarget()
                }
                .menuStyle(.button).menuIndicator(.hidden)
                .accessibilityLabel("プリセット　\(active.name)").help("プリセットを選択　⌘1〜9")
            } else {
                Button(action: desk.newPreset) {
                    Label("プリセットを追加", systemImage: "plus")
                        .lineLimit(1).padding(.horizontal, 10).barTarget()
                }
            }
        }
        .buttonStyle(.plain)
        .modifier(BarControlFeedback(inset: 0, color: .primary))
        .background {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
                .strokeBorder(.primary.opacity(0.13))
                .frame(height: 30)
        }
    }

    private func toolbarActions(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            if width >= 520 {
                Button {
                    model.toggleQuery()
                } label: {
                    HStack(spacing: 4) {
                        Text("検索条件")
                        Image(systemName: model.settings.showsQuery ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12).barTarget()
                }
                .buttonStyle(.plain)
                .modifier(BarControlFeedback(inset: 3, active: model.settings.showsQuery))
                .disabled(model.selected == nil)
            }
            if width > 455 {
                iconButton("magnifyingglass", "一覧を絞り込む　⌘F", active: desk.find) {
                    if desk.find { desk.endFind() } else { desk.beginFind() }
                }
            }
            if width >= 480 {
                Button(action: desk.toggleGrouping) {
                    HStack(spacing: 5) {
                        Image(systemName: "square.stack.3d.up").font(.system(size: 14, weight: .medium))
                        if width >= 770 { Text("リポジトリ別").font(.system(size: 12, weight: .medium)) }
                    }
                    .padding(.horizontal, 12).barTarget()
                }
                .buttonStyle(.plain)
                .modifier(BarControlFeedback(inset: width >= 770 ? 3 : 6, active: model.settings.groupByRepository))
                .help("リポジトリ別の表示を切り替える　⌘G")
                .accessibilityLabel("リポジトリ別").accessibilityValue(model.settings.groupByRepository ? "オン" : "オフ")
            }
            if width > 410 || model.settings.pinned {
                iconButton(model.settings.pinned ? "pin.fill" : "pin", "最前面に固定", active: model.settings.pinned) {
                    model.togglePin()
                }
            }
            Menu {
                presetActions
                Divider()
                if let preset = model.selected, !model.changes.isEmpty {
                    Toggle("変更のあるPRだけを表示", isOn: $desk.changesOnly)
                    Button("表示中の変更をすべて確認済みにする", systemImage: "checkmark.circle") {
                        model.markRead(desk.items, in: preset.id)
                    }
                    .disabled(!desk.items.contains { model.changes[$0.id] != nil })
                    Divider()
                }
                if width < 520 {
                    Button("検索条件を表示／非表示", systemImage: "text.alignleft", action: model.toggleQuery)
                }
                if width <= 455 {
                    Button("一覧を絞り込む", systemImage: "magnifyingglass", action: desk.beginFind)
                }
                Toggle("リポジトリ別に表示", isOn: Binding(get: { model.settings.groupByRepository },
                                                      set: { model.setGrouping($0) }))
                Toggle("最前面に固定", isOn: Binding(get: { model.settings.pinned }, set: { _ in model.togglePin() }))
                Button("ラベルの表示ルール…", systemImage: "tag") { desk.showingLabelRules = true }
                Button("設定…", systemImage: "gearshape") { desk.showingSettings = true }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 16, weight: .medium))
                    .barTarget()
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .modifier(BarControlFeedback())
            .help("プリセット管理と設定").accessibilityLabel("プリセット管理と設定")
        }
    }

    @ViewBuilder private var presetActions: some View {
        Button("プリセットを追加…", systemImage: "plus", action: desk.newPreset)
        if let preset = model.selected {
            Button("プリセットを編集…", systemImage: "pencil") { desk.editing = preset }
            Button("複製して追加…", systemImage: "doc.on.doc") {
                desk.editing = Preset(name: preset.name + " のコピー", query: preset.query)
            }
            Button("プリセットを削除…", systemImage: "trash", role: .destructive) { desk.deleting = preset }
        }
    }

    private var findBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("タイトル・リポジトリ・PR番号", text: $desk.filter)
                .textFieldStyle(.plain).focused($findFocused)
                .task(id: desk.focusRequest) {
                    // Wait until the conditional field joins the window's responder chain.
                    await Task.yield()
                    guard !Task.isCancelled, desk.find else { return }
                    findFocused = true
                }
                .onChange(of: desk.filter) {
                    if let id = model.settings.selectedID { model.recent[id] = desk.items.first?.id }
                }
            Text("\(desk.items.count) 件").font(.caption).foregroundStyle(.secondary)
            Button(action: desk.endFind) {
                Image(systemName: "xmark.circle.fill").barTarget(height: 38)
            }
            .buttonStyle(.plain).modifier(BarControlFeedback())
            .help("絞り込みを閉じる　Esc").accessibilityLabel("閉じる")
        }
        .padding(.leading, 16).padding(.trailing, 4).frame(height: 38)
    }

    @ViewBuilder private func mainList(compact: Bool) -> some View {
        if let preset = model.selected {
            if let result = model.result {
                let listing = desk.listing
                if result.items.isEmpty {
                    empty("条件に一致するPRはありません", "tray", "検索条件を編集", { desk.editing = preset })
                } else if listing.items.isEmpty {
                    empty("絞り込みに一致するPRはありません", "magnifyingglass", "絞り込みを解除", desk.endFind)
                } else {
                    PRList(desk: desk, preset: preset, listing: listing, compact: compact)
                        .id(ListKey(id: preset.id, query: preset.query, filter: desk.filter,
                                    grouped: model.settings.groupByRepository, changesOnly: desk.changesOnly))
                }
            } else if let error = model.error {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle").font(.title).foregroundStyle(.orange)
                    Text("PRを取得できませんでした").font(.headline)
                    Text(error).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                        .multilineTextAlignment(.center).lineLimit(5).frame(maxWidth: 470)
                    HStack {
                        Button("検索条件を編集") { desk.editing = preset }
                        Button("再試行", action: model.refresh).buttonStyle(.borderedProminent)
                    }
                }.padding()
            } else {
                ProgressView("GitHub から取得中…").controlSize(.small)
            }
        } else {
            empty("プリセットがありません", "line.3.horizontal.decrease.circle", "プリセットを追加", desk.newPreset)
        }
    }

    private func footer(compact: Bool) -> some View {
        HStack(spacing: compact ? 4 : 8) {
            if model.loading {
                ProgressView().controlSize(.small)
                Text("更新中…")
            } else if let timestamp = model.result?.timestamp {
                Text(timestamp, format: .dateTime.hour().minute().second())
                    .monospacedDigit()
                if !compact || model.changes.isEmpty { Text("更新") }
            } else { Text("Oplist").fontWeight(.medium) }
            if !model.changes.isEmpty {
                Button {
                    desk.changesOnly.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(.blue).frame(width: 7, height: 7)
                        Text(compact ? "\(model.changes.count)" : "変更 \(model.changes.count)件")
                            .monospacedDigit().fontWeight(.medium)
                        if desk.changesOnly { Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)) }
                    }
                    .foregroundStyle(.blue)
                    .padding(.horizontal, 7).frame(height: 22)
                    .background(.blue.opacity(desk.changesOnly ? 0.17 : 0), in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain).fixedSize()
                .accessibilityLabel("変更のあるPR \(model.changes.count)件")
                .accessibilityValue(desk.changesOnly ? "絞り込み中" : "すべて表示中")
                .help(desk.changesOnly ? "変更の絞り込みを解除" : "変更のあるPRだけを表示")
            }
            Spacer(minLength: 1)
            if !compact && desk.hotkey.value != .off {
                Button(desk.hotkey.value.rawValue) { desk.showingSettings = true }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).padding(.horizontal, 6)
                    .padding(.vertical, 2).background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                    .help("ウィンドウの呼び出しキーを変更")
            }
            refreshControls
        }
        .font(.system(size: 12)).foregroundStyle(.secondary).padding(.leading, compact ? 12 : 16)
        .frame(height: 38).background(Color(nsColor: .windowBackgroundColor))
    }

    private var refreshControls: some View {
        HStack(spacing: 0) {
            Menu {
                Picker("自動更新", selection: Binding(get: { model.settings.interval }, set: { model.setInterval($0) })) {
                    ForEach(RefreshInterval.allCases, id: \.rawValue) { value in Text(value.label).tag(value) }
                }.pickerStyle(.inline)
                Divider()
                Button("設定…") { desk.showingSettings = true }
            } label: {
                HStack(spacing: 6) {
                    Text("自動更新")
                    Text(model.settings.interval.label).monospacedDigit()
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .padding(.horizontal, 10).barTarget(height: 38)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .modifier(BarControlFeedback(inset: 2))
            .help("自動更新の間隔を変更")
            .accessibilityLabel("自動更新").accessibilityValue(model.settings.interval.label)

            Button(action: model.refresh) {
                Image(systemName: "arrow.clockwise").font(.system(size: 15, weight: .medium))
                    .barTarget(height: 38)
            }
            .buttonStyle(.plain)
            .modifier(BarControlFeedback())
            .help("今すぐ更新　⌘R").accessibilityLabel("今すぐ更新　⌘R")
            .disabled(model.loading || model.selected == nil)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func empty(_ message: String, _ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        VStack(spacing: 13) {
            Image(systemName: icon).font(.system(size: 29)).foregroundStyle(.tertiary)
            Text(message).font(.headline)
            Button(label, action: action)
        }
    }

    private func notice(message: String, icon: String, action: (() -> Void)? = nil) -> some View {
        HStack {
            Label(message, systemImage: icon).font(.callout).lineLimit(2).help(message)
            Spacer()
            if let action { Button("設定", action: action).controlSize(.small) }
        }
        .padding(.horizontal, 14).padding(.vertical, 7).background(Color.orange.opacity(0.12))
    }

    private func iconButton(_ symbol: String, _ title: String, active: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .medium)).barTarget()
        }
        .buttonStyle(.plain).modifier(BarControlFeedback(active: active))
        .help(title).accessibilityLabel(title)
    }
}

private extension View {
    // Apply to the label so the padding also responds to clicks.
    func barTarget(height: CGFloat = 44) -> some View {
        frame(minWidth: 44).frame(height: height).contentShape(Rectangle())
    }
}

private struct BarControlFeedback: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false
    var inset: CGFloat = 6
    var color: Color = .secondary
    var active = false

    func body(content: Content) -> some View {
        let highlighted = isEnabled && hovering
        let selected = isEnabled && active
        let opacity = highlighted ? (selected ? 0.22 : 0.13) : (selected ? 0.12 : 0)
        content
            .foregroundStyle(highlighted || selected ? Color.accentColor : color)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.accentColor.opacity(opacity))
                    .frame(height: 30).padding(.horizontal, inset)
            }
            .pointerStyle(isEnabled ? .link : nil)
            .onHover { hovering = $0 }
    }
}

private struct ListKey: Hashable {
    let id: UUID
    let query, filter: String
    let grouped, changesOnly: Bool
}
