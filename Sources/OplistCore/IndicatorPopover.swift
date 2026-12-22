package struct IndicatorPopover {
    package enum Transition {
        case show, hide

        // Leave enough time to cross the gap between the status and the popover.
        package var delay: Duration { self == .show ? .milliseconds(280) : .milliseconds(450) }
    }

    package var overIndicator = false
    package var overDetails = false
    private var pinned = false
    package var isPresented = false {
        didSet {
            if !isPresented {
                overIndicator = false
                overDetails = false
                pinned = false
            }
        }
    }

    package init() {}

    package var pending: Transition? {
        let active = overIndicator || overDetails || pinned
        guard active != isPresented else { return nil }
        return active ? .show : .hide
    }

    package mutating func pin() {
        pinned = true
        isPresented = true
    }

    package mutating func apply(_ transition: Transition) {
        guard pending == transition else { return }
        isPresented = transition == .show
    }
}
