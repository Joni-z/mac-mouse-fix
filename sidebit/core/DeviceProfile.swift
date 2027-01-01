import Foundation

public struct MouseDescription: Equatable, Sendable {
    public var vendorID: Int
    public var productID: Int
    public var transport: String
    public var name: String
    public var descriptor: [UInt8]
    /// macOS's own number for this connection. Two entries with the same number are the same thing.
    public var entryID: UInt64
    /// The same for every entry that belongs to one physical mouse. Empty when macOS does not say.
    public var physicalID: String

    public init(vendorID: Int, productID: Int, transport: String, name: String, descriptor: [UInt8],
                entryID: UInt64 = 0, physicalID: String = "") {
        self.entryID = entryID
        self.physicalID = physicalID
        self.vendorID = vendorID
        self.productID = productID
        self.transport = transport
        self.name = name
        self.descriptor = descriptor
    }

    public var isBluetooth: Bool { transport.lowercased().contains("bluetooth") }
    public var modelKey: String { "\(vendorID):\(productID)" }
}

/// Values reported by the community project newsman1/lofree-touch-macos (MIT) for one Touch@LOFREE.
public enum OE909 {
    public static let vendorID = 9354
    public static let productID = 33382
    public static let descriptor: [UInt8] = [
        0x05, 0x01, 0x09, 0x02, 0xA1, 0x01, 0x85, 0x03, 0x09, 0x01, 0xA1, 0x00, 0x05, 0x09, 0x19, 0x01,
        0x29, 0x03, 0x15, 0x00, 0x25, 0x01, 0x75, 0x01, 0x95, 0x05, 0x81, 0x02, 0x75, 0x03, 0x95, 0x01,
        0x81, 0x01, 0x05, 0x01, 0x09, 0x30, 0x09, 0x31, 0x16, 0x01, 0x80, 0x26, 0xFF, 0x7F, 0x75, 0x10,
        0x95, 0x02, 0x81, 0x06, 0x09, 0x38, 0x15, 0x81, 0x25, 0x7F, 0x75, 0x08, 0x95, 0x01, 0x81, 0x06,
        0x05, 0x0C, 0x0A, 0x38, 0x02, 0x95, 0x01, 0x75, 0x08, 0x81, 0x06, 0xC0, 0xC0, 0x06, 0x01, 0xFF,
        0x09, 0x01, 0xA1, 0x01, 0x85, 0x05, 0x09, 0x05, 0x15, 0x00, 0x26, 0xFF, 0x00, 0x75, 0x08, 0x95,
        0x04, 0xB1, 0x02, 0xC0,
    ]

    static func looksLike(_ mouse: MouseDescription) -> Bool {
        let name = mouse.name.lowercased()
        return (mouse.vendorID == vendorID && mouse.productID == productID)
            || name.contains("lofree") || name.contains("oe909")
    }
}

public enum MouseVerdict: Equatable, Sendable {
    /// `matchesSample` is true when the descriptor is byte-identical to the community sample.
    case supported(SideButtonLayout, matchesSample: Bool)
    /// It is the right mouse, but it is on the receiver or the cable.
    case wrongConnection
    /// It is the right mouse, and macOS already sees its side buttons.
    case native
    /// It is the right mouse, but its reports do not have the expected shape.
    case unknownFormat
    /// Not a known model, but it hides its side buttons the same way. Needs the user's say-so.
    case lookalike(SideButtonLayout)
    case unrelated
}

public func judge(_ mouse: MouseDescription, approvedModels: Set<String> = []) -> MouseVerdict {
    let analysis = analyzeLayout(descriptor: mouse.descriptor)
    guard analysis != .keyboard else { return .unrelated }
    guard OE909.looksLike(mouse) || approvedModels.contains(mouse.modelKey) else {
        if mouse.isBluetooth, case .hiddenSideButtons(let layout) = analysis, layout.hasUnnamedButtonBits {
            return .lookalike(layout)
        }
        return .unrelated
    }
    guard mouse.isBluetooth else { return .wrongConnection }
    switch analysis {
    case .hiddenSideButtons(let layout):
        return .supported(layout, matchesSample: mouse.descriptor == OE909.descriptor)
    case .alreadyDeclared: return .native
    case .noSideButtons: return .unknownFormat
    // Without a readable descriptor there is no proof that this is not a keyboard.
    case .unreadable, .keyboard: return .unrelated
    }
}

public struct MouseChoice: Equatable, Sendable {
    public var state: MouseState
    /// The mouse to open, if any.
    public var mouse: MouseDescription?
    public var layout: SideButtonLayout?
}

/// Picks the one mouse to work with out of everything macOS lists.
public func chooseMouse(from listed: [MouseDescription], approvedModels: Set<String> = []) -> MouseChoice {
    // A fixed order, so that the choice does not jump between equivalent entries.
    let judged = listed.sorted { $0.entryID < $1.entryID }.map { ($0, judge($0, approvedModels: approvedModels)) }

    // macOS lists a mouse once per search criterion it meets, and may give one mouse several entries.
    var seen = Set<String>()
    let supported = judged.compactMap { mouse, verdict -> (MouseDescription, SideButtonLayout)? in
        guard case .supported(let layout, _) = verdict else { return nil }
        let identity = mouse.physicalID.isEmpty ? "entry \(mouse.entryID)" : mouse.physicalID
        return seen.insert(identity).inserted ? (mouse, layout) : nil
    }
    if supported.count > 1 { return MouseChoice(state: .several) }
    if let (mouse, layout) = supported.first { return MouseChoice(state: .found, mouse: mouse, layout: layout) }
    if let (mouse, _) = judged.first(where: { $0.1 == .unknownFormat }) {
        return MouseChoice(state: .unknownFormat, mouse: mouse)
    }
    if judged.contains(where: { $0.1 == .native }) { return MouseChoice(state: .native) }
    if judged.contains(where: { $0.1 == .wrongConnection }) { return MouseChoice(state: .wrongConnection) }
    let lookalikes = judged.filter { if case .lookalike = $0.1 { return true } else { return false } }
    if let (mouse, _) = lookalikes.first, Set(lookalikes.map(\.0.modelKey)).count == 1 {
        return MouseChoice(state: .lookalike, mouse: mouse)
    }
    return MouseChoice(state: .missing)
}
