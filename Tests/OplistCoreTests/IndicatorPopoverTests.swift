import Testing
@testable import OplistCore

@Test("Passing over an approval or CI cell briefly does not open the popover")
func briefHover() {
    var popup = IndicatorPopover()
    popup.overIndicator = true
    #expect(popup.pending == .show)
    #expect(!popup.isPresented)
    popup.overIndicator = false
    #expect(popup.pending == nil)
    popup.apply(.show)
    #expect(!popup.isPresented)
}

@Test("Hover opens details and lets the pointer travel to a review or log link before closing")
func hoverDetails() {
    var popup = IndicatorPopover()
    popup.overIndicator = true
    popup.apply(.show)
    #expect(popup.isPresented)
    popup.overIndicator = false
    #expect(popup.pending == .hide)
    #expect(popup.isPresented)
    popup.overDetails = true
    #expect(popup.pending == nil)
    popup.apply(.hide)
    #expect(popup.isPresented)
    popup.overDetails = false
    #expect(popup.pending == .hide)
    popup.apply(.hide)
    #expect(!popup.isPresented)
}

@Test("Clicking pins details immediately and dismissal cancels any pending hover")
func clickDetails() {
    var popup = IndicatorPopover()
    popup.overIndicator = true
    popup.pin()
    #expect(popup.isPresented)
    popup.overIndicator = false
    #expect(popup.pending == nil)
    popup.overIndicator = true
    popup.isPresented = false
    popup.apply(.show)
    #expect(!popup.isPresented)
    #expect(popup.pending == nil)
    popup.overIndicator = true
    #expect(popup.pending == .show)
}
