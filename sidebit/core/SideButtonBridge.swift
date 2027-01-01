import Foundation

/// Counters for the status window and the diagnostic report. Kept in memory only.
/// Pointer movement is never recorded.
public struct BridgeStatistics: Sendable {
    public var reports = 0
    public var malformedInARow = 0
    public var malformed = 0
    public var presses: [SideButton: Int] = [:]
    public var releases: [SideButton: Int] = [:]
    /// Every value seen in the byte that holds the mouse buttons.
    public var buttonBytes: [UInt8: Int] = [:]
    /// Report ID and length, to spot a firmware that uses a different format.
    public var shapes: [String: Int] = [:]
    /// Contents of the mouse's secondary reports, in case the side buttons turn up there.
    public var otherReports: [String] = []

    public init() {}

    public func presses(of button: SideButton) -> Int { presses[button] ?? 0 }
    public var hasSeenBothButtons: Bool { SideButton.allCases.allSatisfy { presses(of: $0) > 0 } }
    public var hasSeenAnyButton: Bool { SideButton.allCases.contains { presses(of: $0) > 0 } }
}

/// Raw reports in, mouse button events out.
public final class SideButtonBridge {
    private let emitter: SideButtonEmitter
    private var tracker = SideButtonTracker()
    private var layout: SideButtonLayout?
    public private(set) var statistics = BridgeStatistics()
    public var pressed: Set<SideButton> { tracker.pressed }
    /// Called for every press and release, whether or not it is forwarded.
    public var onEdge: ((SideEdge) -> Void)?

    /// Input is always tracked; events are only sent while this is true.
    public var isForwarding = false {
        didSet { if !isForwarding { emitter.releaseAll() } }
    }

    public init(emitter: SideButtonEmitter) { self.emitter = emitter }

    /// A nil layout means "listen for diagnostics, never forward".
    public func connect(layout: SideButtonLayout?) {
        disconnect()
        self.layout = layout
        statistics = BridgeStatistics()
    }

    public func disconnect() {
        emitter.releaseAll()
        tracker.reset()
        layout = nil
    }

    public func receive(reportID: UInt32, bytes: [UInt8]) {
        statistics.reports += 1
        let shape = "id=\(reportID) len=\(bytes.count)"
        if statistics.shapes[shape] != nil || statistics.shapes.count < 16 {
            statistics.shapes[shape, default: 0] += 1
        }
        guard let layout else { return }

        switch layout.read(reportID: reportID, bytes: bytes) {
        case .otherReport:
            let text = "id=\(reportID): " + bytes.prefix(16).map { String(format: "%02X", $0) }.joined(separator: " ")
            if statistics.otherReports.count < 16, !statistics.otherReports.contains(text) {
                statistics.otherReports.append(text)
            }
        case .malformed:
            statistics.malformed += 1
            statistics.malformedInARow += 1
            emitter.releaseAll()
            tracker.reset()
        case .state(let state, let buttonByte):
            statistics.malformedInARow = 0
            statistics.buttonBytes[buttonByte, default: 0] += 1
            for edge in tracker.consume(state) {
                switch edge {
                case .down(let button): statistics.presses[button, default: 0] += 1
                case .up(let button): statistics.releases[button, default: 0] += 1
                }
                if isForwarding { emitter.apply(edge) }
                onEdge?(edge)
            }
        }
    }
}
