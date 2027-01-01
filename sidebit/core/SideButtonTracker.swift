public enum SideEdge: Equatable, Sendable {
    case down(SideButton)
    case up(SideButton)
}

/// Turns a stream of "these buttons are held" states into press and release edges.
/// The two buttons are independent: holding one never affects the other.
public struct SideButtonTracker: Sendable {
    public private(set) var pressed = Set<SideButton>()
    /// After (re)connecting, a button that is already held must not count as a new click.
    private var waitingForNeutral = true

    public init() {}

    public mutating func consume(_ state: Set<SideButton>) -> [SideEdge] {
        if waitingForNeutral {
            if state.isEmpty { waitingForNeutral = false }
            return []
        }
        let previous = pressed
        pressed = state
        return SideButton.allCases.compactMap { button in
            switch (previous.contains(button), state.contains(button)) {
            case (false, true): return .down(button)
            case (true, false): return .up(button)
            default: return nil
            }
        }
    }

    public mutating func reset() {
        pressed = []
        waitingForNeutral = true
    }
}
