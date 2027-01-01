import Foundation
import IOKit.hid
import SideBitCore

private func entryID(of device: IOHIDDevice) -> UInt64 {
    var id: UInt64 = 0
    IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(device), &id)
    return id
}

/// A mouse gets a new entry whenever it reconnects, for example after sleep. Its old entry can no longer be opened.
private func isConnected(entryID: UInt64) -> Bool {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(entryID))
    guard service != 0 else { return false }
    IOObjectRelease(service)
    return true
}

/// Finds mice and reads raw reports from the one that was chosen.
/// Only `open` reads from a device; listing them does not. No device is ever opened exclusively.
final class MouseReader {
    struct Candidate {
        let device: IOHIDDevice
        let description: MouseDescription
    }

    var onDevicesChanged: (() -> Void)?
    var onReport: ((UInt32, [UInt8]) -> Void)?
    /// Called before the device goes away, so that held buttons can be released.
    var onClosed: (() -> Void)?

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private var opened: (device: IOHIDDevice, entryID: UInt64)?
    /// Kept for good, because macOS may still deliver one pending report right after closing.
    private let buffer: UnsafeMutableBufferPointer<UInt8> = {
        let buffer = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: 4096)
        buffer.initialize(repeating: 0)
        return buffer
    }()

    var isOpen: Bool { opened != nil }

    func start() {
        let mice: [[String: Any]] = [
            [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Mouse],
            [kIOHIDVendorIDKey: OE909.vendorID, kIOHIDProductIDKey: OE909.productID],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(manager, mice as CFArray)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { context, _, _, _ in
            Unmanaged<MouseReader>.fromOpaque(context!).takeUnretainedValue().onDevicesChanged?()
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { context, _, _, device in
            let reader = Unmanaged<MouseReader>.fromOpaque(context!).takeUnretainedValue()
            if let current = reader.opened, CFEqual(current.device, device) || current.entryID == entryID(of: device) {
                reader.close()
            }
            // The departing device is still listed while this callback runs, so look again afterwards.
            DispatchQueue.main.async { reader.onDevicesChanged?() }
        }, context)
        // Common modes: keep working while a menu is open. The manager itself is never opened.
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    }

    /// Every mouse once. The manager itself returns a separate, unequal object for each
    /// search criterion a mouse meets, so an OE909 would otherwise appear twice.
    func candidates() -> [Candidate] {
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }
        var seen = Set<UInt64>()
        return devices.filter {
            let id = entryID(of: $0)
            return seen.insert(id).inserted && isConnected(entryID: id)
        }.map { device in
            func value<T>(_ key: String) -> T? { IOHIDDeviceGetProperty(device, key as CFString) as? T }
            let descriptor: Data = value(kIOHIDReportDescriptorKey) ?? Data()
            let serial: String = value(kIOHIDSerialNumberKey) ?? ""
            let location: Int = value(kIOHIDLocationIDKey) ?? 0
            return Candidate(device: device, description: MouseDescription(
                vendorID: value(kIOHIDVendorIDKey) ?? 0, productID: value(kIOHIDProductIDKey) ?? 0,
                transport: value(kIOHIDTransportKey) ?? "", name: value(kIOHIDProductKey) ?? "",
                descriptor: [UInt8](descriptor), entryID: entryID(of: device),
                physicalID: serial.isEmpty && location == 0 ? "" : "\(serial)@\(location)"
            ))
        }
    }

    func isReading(entryID: UInt64) -> Bool { opened?.entryID == entryID }

    /// Returns `kIOReturnSuccess` or the reason macOS refused.
    func open(_ device: IOHIDDevice) -> IOReturn {
        close()
        let result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else { return result }

        let declared = IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? Int ?? 0
        let size = min(max(declared, 64), buffer.count)
        opened = (device, entryID(of: device))
        IOHIDDeviceRegisterInputReportCallback(device, buffer.baseAddress!, size, { context, result, _, type, id, report, length in
            guard result == kIOReturnSuccess, type == kIOHIDReportTypeInput, length >= 0, let context else { return }
            let reader = Unmanaged<MouseReader>.fromOpaque(context).takeUnretainedValue()
            reader.onReport?(id, Array(UnsafeBufferPointer(start: report, count: length)))
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        return result
    }

    func close() {
        guard let (device, _) = opened else { return }
        opened = nil
        onClosed?()
        // Stay scheduled: unscheduling would also silence the manager's removal notice for this device.
        // macOS finds the callback to remove by its original context.
        IOHIDDeviceRegisterInputReportCallback(device, buffer.baseAddress!, 0, nil, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
    }
}
