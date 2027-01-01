// Test only: what SideBit does around sleep, with any mouse of the test machine.
import Foundation
import IOKit.hid
import SideBitCore
setvbuf(stdout, nil, _IONBF, 0)
func wait(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
let reader = MouseReader()
reader.onDevicesChanged = { print("  macOS reports a change") }
reader.start(); wait(2)
/// SideBit works with the oldest entry of a mouse.
func pick() -> MouseReader.Candidate? {
    let mice = reader.candidates().filter { (IOHIDDeviceGetProperty($0.device, kIOHIDPrimaryUsageKey as CFString) as? Int) == 2 }
        .sorted { $0.description.entryID < $1.description.entryID }
    print("  mice:", mice.map { $0.description.entryID })
    return mice.first
}
func open(_ label: String) -> Bool {
    guard let mouse = pick() else { print(label, "NO MOUSE"); return false }
    let result = reader.open(mouse.device)
    print(label, String(format: "0x%08X", UInt32(bitPattern: result)), result == kIOReturnSuccess ? "OK" : "FAILED")
    return result == kIOReturnSuccess
}
_ = open("before sleep:"); wait(1)
reader.close(); print("sleep: reader closed"); wait(1)
_ = open("woke up, same connection:"); wait(1)
reader.close(); print("sleep: reader closed")
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo"); p.arguments = ["/tmp/replug"]; try! p.run()
while p.isRunning { wait(0.1) }
wait(6)
var ok = false
for i in 1...3 { ok = open("woke up, mouse reconnected, try \(i):"); if ok { break }; wait(2) }
print(ok ? "RESULT: works after reconnecting" : "RESULT: stuck after reconnecting")
