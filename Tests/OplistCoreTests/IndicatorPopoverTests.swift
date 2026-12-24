import Testing
@testable import OplistCore

@MainActor @Test("A brief hover or a row leaving the list cancels the pending panel")
func briefHover() async throws {
    let clock = ClockStub()
    let popup = IndicatorPopover(sleep: { await clock.wait($0) })
    let target = IndicatorPopover.Target("one", .approval)
    popup.hover(target, inside: true)
    try await eventually { await clock.delays == [.milliseconds(280)] }
    #expect(popup.presented == nil)
    popup.hover(target, inside: false)
    await clock.tick()
    popup.hover(target, inside: true)
    try await eventually { await clock.delays.count == 2 }
    #expect(popup.presented == nil)
    popup.remove(target)
    await clock.tick()
    await Task.yield()
    #expect(popup.presented == nil)
}

@MainActor @Test("Hover lets the pointer cross the gap to a review or log link before closing")
func hoverDetails() async throws {
    let clock = ClockStub()
    let popup = IndicatorPopover(sleep: { await clock.wait($0) })
    let target = IndicatorPopover.Target("one", .ci)
    popup.hover(target, inside: true)
    try await eventually { await clock.delays.count == 1 }
    await clock.tick()
    try await eventually { popup.presented == target }
    popup.hover(target, inside: false)
    try await eventually { await clock.delays == [.milliseconds(280), .milliseconds(450)] }
    popup.hoverDetails(target, inside: true)
    await clock.tick()
    await Task.yield()
    #expect(popup.presented == target)
    popup.hoverDetails(target, inside: false)
    try await eventually { await clock.delays.count == 3 }
    await clock.tick()
    try await eventually { popup.presented == nil }
}

@MainActor @Test("Only the latest hover can open a panel, even if earlier callbacks arrive late")
func switchIndicator() async throws {
    let clock = ClockStub()
    let popup = IndicatorPopover(sleep: { await clock.wait($0) })
    let a = IndicatorPopover.Target("one", .approval)
    let b = IndicatorPopover.Target("one", .ci)
    popup.hover(a, inside: true)
    try await eventually { await clock.delays.count == 1 }
    popup.hover(b, inside: true)
    popup.hover(a, inside: false)
    try await eventually { await clock.delays.count == 2 }
    await clock.tick()
    await clock.tick()
    try await eventually { popup.presented == b }
    popup.dismiss(a)
    popup.remove(a)
    #expect(popup.presented == b)
    popup.remove(b)
    #expect(popup.presented == nil)
}

@MainActor @Test("Click pins immediately, overrides pending hover and releases on dismissal")
func clickDetails() async throws {
    let clock = ClockStub()
    let popup = IndicatorPopover(sleep: { await clock.wait($0) })
    let a = IndicatorPopover.Target("one", .ci)
    let b = IndicatorPopover.Target("two", .changes)
    popup.hover(a, inside: true)
    try await eventually { await clock.delays.count == 1 }
    popup.pin(b)
    #expect(popup.presented == b)
    popup.hover(a, inside: false)
    popup.hover(b, inside: true)
    popup.hover(b, inside: false)
    await clock.tick()
    await Task.yield()
    #expect(popup.presented == b)
    popup.dismiss(b)
    #expect(popup.presented == nil)
    popup.pin(a)
    popup.remove(a)
    #expect(popup.presented == nil)
}
