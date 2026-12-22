import SwiftUI
import OplistCore

struct IndicatorButton<Label: View, Details: View>: View {
    @ViewBuilder let label: () -> Label
    @ViewBuilder let details: () -> Details
    @State private var popup = IndicatorPopover()

    var body: some View {
        Button {
            popup.pin()
        } label: {
            label()
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 6).frame(height: 20)
                .background(Color.primary.opacity(popup.overIndicator || popup.isPresented ? 0.08 : 0),
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                // Keep the full column interactive without painting its empty space.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .onHover { popup.overIndicator = $0 }
        .task(id: popup.pending) {
            guard let transition = popup.pending else { return }
            do { try await Task.sleep(for: transition.delay) }
            catch { return }
            popup.apply(transition)
        }
        .popover(isPresented: $popup.isPresented, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
            details()
                .contentShape(Rectangle())
                .onHover { popup.overDetails = $0 }
                .onExitCommand { popup.isPresented = false }
        }
        .onDisappear { popup.isPresented = false }
    }
}

struct IndicatorPanel<Heading: View, Content: View>: View {
    let fetchedAt: Date?
    let linkTitle: String
    let destination: URL
    @ViewBuilder let heading: () -> Heading
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                heading()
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
            ViewThatFits(in: .vertical) {
                content().fixedSize(horizontal: false, vertical: true)
                ScrollView { content() }
            }
            .frame(maxHeight: 310)
            Divider()
            HStack {
                Text("⌘R で更新").foregroundStyle(.secondary)
                Spacer()
                Link(destination: destination) {
                    HStack(spacing: 4) {
                        Text(linkTitle)
                        Image(systemName: "arrow.up.right")
                    }
                }
                .buttonStyle(.plain).foregroundStyle(.tint)
                .help(destination.absoluteString)
            }
            .font(.system(size: 12)).padding(.horizontal, 16).padding(.vertical, 11)
        }
    }
}
