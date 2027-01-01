import Foundation

/// One `Input` item of a HID report descriptor.
struct HIDInputField {
    var reportID: UInt8
    /// Offset from the start of the report, counting the leading report-ID byte if there is one.
    var bitOffset: Int
    var bitSize: Int
    var count: Int
    var isConstant: Bool
    var isVariable: Bool
    var usagePage: UInt32
    var usageMin: UInt32?
    var usageMax: UInt32?
    var usages: [UInt32]
    /// Usage page and usage of the enclosing application collection.
    var application: (page: UInt32, usage: UInt32)?

    var bitRange: Range<Int> { bitOffset..<(bitOffset + bitSize * count) }

    /// Highest usage this field names, e.g. 3 for "Button 1...3".
    var highestUsage: Int {
        Int(max(usageMax ?? 0, usages.max() ?? 0))
    }
    var lowestUsage: Int {
        Int(usageMin ?? usages.min() ?? 0)
    }
}

struct HIDDescriptor {
    var inputs: [HIDInputField] = []
    /// Input report length in bits per report ID, counting the report-ID byte.
    var inputBits: [UInt8: Int] = [:]
    var usesReportIDs = false
    /// True if any part of the device can type, including keyboards that double as a mouse.
    var hasKeyboard = false

    /// Larger than any real mouse report. Bounds the arithmetic on hostile or damaged descriptors.
    private static let maximumReportBits = 8 * 4096

    /// Returns nil when the descriptor is damaged.
    init?(_ data: [UInt8]) {
        struct Globals {
            var usagePage: UInt32 = 0
            var reportSize = 0
            var reportCount = 0
            var reportID: UInt8 = 0
        }
        var globals = Globals()
        var stack: [Globals] = []
        var usages: [UInt32] = []
        var usageMin: UInt32?
        var usageMax: UInt32?
        var collections: [(page: UInt32, usage: UInt32)?] = []

        var index = 0
        while index < data.count {
            let prefix = data[index]
            index += 1
            if prefix == 0xFE {  // Long item: size byte, tag byte, payload.
                guard index + 1 < data.count else { return nil }
                index += 2 + Int(data[index])
                guard index <= data.count else { return nil }
                continue
            }
            let size = [0, 1, 2, 4][Int(prefix & 0x03)]
            guard index + size <= data.count else { return nil }
            var value: UInt32 = 0
            for byte in 0..<size { value |= UInt32(data[index + byte]) << UInt32(8 * byte) }
            index += size

            switch prefix & 0xFC {
            // Global items
            case 0x04: globals.usagePage = value
            case 0x74: globals.reportSize = Int(value)
            case 0x94: globals.reportCount = Int(value)
            case 0x84:
                guard value > 0, value <= 0xFF else { return nil }
                globals.reportID = UInt8(value)
                usesReportIDs = true
            case 0xA4: stack.append(globals)
            case 0xB4:
                guard let restored = stack.popLast() else { return nil }
                globals = restored

            // Local items. A four-byte usage carries its own page in the upper half.
            case 0x08: usages.append(value & 0xFFFF)
            case 0x18: usageMin = value & 0xFFFF
            case 0x28: usageMax = value & 0xFFFF

            // Main items
            case 0xA0:
                if value == 0x01 {
                    let usage = usages.first ?? 0
                    if globals.usagePage == 0x01, usage == 0x06 || usage == 0x07 { hasKeyboard = true }
                    collections.append((globals.usagePage, usage))
                } else {
                    collections.append(nil)
                }
                usages = []; usageMin = nil; usageMax = nil
            case 0xC0:
                guard collections.popLast() != nil else { return nil }
                usages = []; usageMin = nil; usageMax = nil
            case 0x80:
                guard globals.reportSize <= Self.maximumReportBits,
                      globals.reportCount <= Self.maximumReportBits else { return nil }
                let start = inputBits[globals.reportID] ?? (globals.reportID == 0 ? 0 : 8)
                let end = start + globals.reportSize * globals.reportCount
                guard end <= Self.maximumReportBits else { return nil }
                inputs.append(HIDInputField(
                    reportID: globals.reportID, bitOffset: start,
                    bitSize: globals.reportSize, count: globals.reportCount,
                    isConstant: value & 0x01 != 0, isVariable: value & 0x02 != 0,
                    usagePage: globals.usagePage, usageMin: usageMin, usageMax: usageMax, usages: usages,
                    application: collections.compactMap { $0 }.first
                ))
                inputBits[globals.reportID] = end
                if globals.usagePage == 0x07 { hasKeyboard = true }
                usages = []; usageMin = nil; usageMax = nil
            case 0x90, 0xB0:  // Output, Feature
                usages = []; usageMin = nil; usageMax = nil
            default: break
            }
        }
        guard collections.isEmpty else { return nil }
    }
}
