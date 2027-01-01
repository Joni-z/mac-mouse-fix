import CoreGraphics

/// Produces ordinary "extra mouse button" events and remembers which ones are still down.
public final class SideButtonEmitter {
    /// "SideBit" in ASCII, so that our own events can be told apart.
    public static let marker: Int64 = 0x53_69_64_65_42_69_74

    private let source: CGEventSource?
    private let location: () -> CGPoint?
    private let flags: () -> CGEventFlags
    private let post: (CGEvent) -> Void
    public private(set) var held = Set<SideButton>()

    public init(
        location: @escaping () -> CGPoint? = { CGEvent(source: nil)?.location },
        flags: @escaping () -> CGEventFlags = { CGEventSource.flagsState(.combinedSessionState) },
        // Mac Mouse Fix listens at the HID level. An event posted any later never reaches it.
        post: @escaping (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }
    ) {
        source = CGEventSource(stateID: .hidSystemState)
        // By default macOS may ignore the real mouse for 0.25 s after a synthetic event.
        source?.localEventsSuppressionInterval = 0
        self.location = location
        self.flags = flags
        self.post = post
    }

    public func apply(_ edge: SideEdge) {
        switch edge {
        case .down(let button):
            guard !held.contains(button), let event = makeEvent(button, down: true) else { return }
            held.insert(button)
            post(event)
        case .up(let button):
            // Never release something we did not press.
            guard held.remove(button) != nil, let event = makeEvent(button, down: false) else { return }
            post(event)
        }
    }

    public func releaseAll() {
        for button in SideButton.allCases where held.contains(button) { apply(.up(button)) }
    }

    private func makeEvent(_ button: SideButton, down: Bool) -> CGEvent? {
        guard let event = CGEvent(
            mouseEventSource: source, mouseType: down ? .otherMouseDown : .otherMouseUp,
            mouseCursorPosition: location() ?? .zero, mouseButton: .center
        ) else { return nil }
        event.setIntegerValueField(.mouseEventButtonNumber, value: button.quartzNumber)
        event.setIntegerValueField(.mouseEventClickState, value: 1)
        // Mac Mouse Fix reads the pressure, not the event type, to tell a press from a release.
        event.setDoubleValueField(.mouseEventPressure, value: down ? 1 : 0)
        event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        event.flags = flags()
        return event
    }
}
