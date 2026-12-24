import SwiftUI
import OplistCore

struct IndicatorButton<Label: View, Details: View>: View {
    let popup: IndicatorPopover
    let target: IndicatorPopover.Target
    @ViewBuilder let label: () -> Label
    @ViewBuilder let details: () -> Details
    @State private var hovering = false

    var body: some View {
        Button {
            popup.pin(target)
        } label: {
            label()
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 6).frame(height: 20)
                .background(Color.primary.opacity(hovering || popup.presented == target ? 0.08 : 0),
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                // Keep the full column interactive without painting its empty space.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
        .onHover { inside in
            hovering = inside
            popup.hover(target, inside: inside)
        }
        .background {
            if popup.presented == target {
                Color.clear.popover(isPresented: Binding(
                    get: { popup.presented == target },
                    set: { if !$0 { popup.dismiss(target) } }
                ), arrowEdge: .top) {
                    details()
                        .contentShape(Rectangle())
                        .onHover { popup.hoverDetails(target, inside: $0) }
                        .onExitCommand { popup.dismiss(target) }
                }
            }
        }
        .onDisappear { popup.remove(target) }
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
