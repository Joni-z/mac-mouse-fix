import Foundation

/// The two buttons macOS drops. Raw values are the numbers Mac Mouse Fix shows.
public enum SideButton: Int, CaseIterable, Sendable {
    case button4 = 4
    case button5 = 5

    /// Quartz counts mouse buttons from zero.
    public var quartzNumber: Int64 { Int64(rawValue - 1) }
}

/// Where the side buttons live inside one mouse's raw input report.
public struct SideButtonLayout: Equatable, Sendable {
    /// Zero when the mouse does not number its reports.
    public let reportID: UInt8
    /// Counts the leading report-ID byte, if there is one.
    public let reportLength: Int
    /// How many buttons the mouse admits to having.
    public let declaredButtons: Int
    /// Absolute bit position of "Button 1" in the report.
    public let firstButtonBit: Int
    /// The descriptor reserves more button bits than it names, which is the OE909's telltale mistake.
    /// False when the bits are ordinary padding, as on any plain two- or three-button mouse.
    public let hasUnnamedButtonBits: Bool

    public enum Reading: Equatable, Sendable {
        case state(Set<SideButton>, buttonByte: UInt8)
        /// A different report from the same mouse, such as battery level.
        case otherReport
        case malformed
    }

    public func read(reportID id: UInt32, bytes: [UInt8]) -> Reading {
        guard id == UInt32(reportID) else { return .otherReport }
        var report = bytes
        // macOS hands over the report-ID byte as part of the report. Accept it missing as well.
        if reportID != 0, bytes.count == reportLength - 1 { report.insert(reportID, at: 0) }
        guard report.count == reportLength, reportID == 0 || report[0] == reportID else { return .malformed }

        var pressed = Set<SideButton>()
        for button in SideButton.allCases {
            let bit = firstButtonBit + button.rawValue - 1
            if report[bit / 8] & (1 << UInt8(bit % 8)) != 0 { pressed.insert(button) }
        }
        return .state(pressed, buttonByte: report[firstButtonBit / 8])
    }
}

public enum LayoutAnalysis: Equatable, Sendable {
    /// The report has room for buttons 4 and 5, but the descriptor does not declare them.
    case hiddenSideButtons(SideButtonLayout)
    /// macOS already understands these buttons. Forwarding them would double every click.
    case alreadyDeclared(Int)
    case noSideButtons
    /// The same device can type. It must never be opened, whatever else it contains.
    case keyboard
    case unreadable
}

/// Works out the layout from the mouse's own descriptor, so that a firmware
/// revision which moves the button byte does not need a new release.
public func analyzeLayout(descriptor data: [UInt8]) -> LayoutAnalysis {
    guard !data.isEmpty, let descriptor = HIDDescriptor(data) else { return .unreadable }

    guard !descriptor.hasKeyboard else { return .keyboard }

    let buttonFields = descriptor.inputs.filter { field in
        guard let application = field.application else { return false }
        let isMouse = application.page == 0x01 && (application.usage == 0x01 || application.usage == 0x02)
        return isMouse && field.usagePage == 0x09 && !field.isConstant && field.isVariable && field.bitSize == 1
            && field.count > 0
    }
    guard let primary = buttonFields.first(where: { $0.lowestUsage == 1 }) else { return .noSideButtons }
    let declared = buttonFields.map(\.highestUsage).max() ?? 0
    // One hidden button next to a declared one has never been observed; leave such a mouse alone.
    guard declared < SideButton.button4.rawValue else { return .alreadyDeclared(declared) }

    let reportBits = descriptor.inputBits[primary.reportID] ?? 0
    guard reportBits % 8 == 0 else { return .noSideButtons }

    // Both bits must be undeclared button bits or padding, never motion or wheel data.
    for button in SideButton.allCases {
        let bit = primary.bitOffset + button.rawValue - 1
        let isSpare = descriptor.inputs.contains { field in
            field.reportID == primary.reportID && field.bitRange.contains(bit)
                && (field.isConstant || field.bitOffset == primary.bitOffset)
        }
        guard isSpare, bit / 8 == primary.bitOffset / 8 else { return .noSideButtons }
    }
    return .hiddenSideButtons(SideButtonLayout(
        reportID: primary.reportID, reportLength: reportBits / 8,
        declaredButtons: declared, firstButtonBit: primary.bitOffset,
        hasUnnamedButtonBits: primary.count >= SideButton.button5.rawValue
    ))
}
