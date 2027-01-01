// Test only. Loaded into the helper: presents one real mouse of this machine as an OE909 and plays side button reports.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/hid/IOHIDLib.h>
#define INTERPOSE(new, old) __attribute__((used, section("__DATA,__interpose"))) static struct { const void *n, *o; } i_##old = { (const void *)&new, (const void *)&old };

static const uint8_t desc[] = {
    0x05,0x01,0x09,0x02,0xA1,0x01,0x85,0x03,0x09,0x01,0xA1,0x00,0x05,0x09,0x19,0x01,
    0x29,0x03,0x15,0x00,0x25,0x01,0x75,0x01,0x95,0x05,0x81,0x02,0x75,0x03,0x95,0x01,
    0x81,0x01,0x05,0x01,0x09,0x30,0x09,0x31,0x16,0x01,0x80,0x26,0xFF,0x7F,0x75,0x10,
    0x95,0x02,0x81,0x06,0x09,0x38,0x15,0x81,0x25,0x7F,0x75,0x08,0x95,0x01,0x81,0x06,
    0x05,0x0C,0x0A,0x38,0x02,0x95,0x01,0x75,0x08,0x81,0x06,0xC0,0xC0,0x06,0x01,0xFF,
    0x09,0x01,0xA1,0x01,0x85,0x05,0x09,0x05,0x15,0x00,0x26,0xFF,0x00,0x75,0x08,0x95,
    0x04,0xB1,0x02,0xC0,
};
static IOHIDDeviceRef mouse;
static IOHIDReportCallback report; static void *reportContext;
static IOHIDDeviceCallback removed; static void *removedContext; static IOHIDManagerRef manager;

static void say(NSString *s) {
    FILE *f = fopen("/tmp/out/events.txt", "a"); if (!f) return;
    fprintf(f, "%.3f %s\n", CFAbsoluteTimeGetCurrent(), s.UTF8String); fclose(f);
}

static BOOL isMouse(IOHIDDeviceRef d) {
    return [(__bridge id)IOHIDDeviceGetProperty(d, CFSTR(kIOHIDPrimaryUsagePageKey)) isEqual:@1] && [(__bridge id)IOHIDDeviceGetProperty(d, CFSTR(kIOHIDPrimaryUsageKey)) isEqual:@2];
}
static CFTypeRef getProperty(IOHIDDeviceRef d, CFStringRef key) {
    CFTypeRef real = IOHIDDeviceGetProperty(d, key);
    if (!isMouse(d)) return real;
    static NSDictionary *fake; if (!fake) fake = @{ @kIOHIDVendorIDKey:@9354, @kIOHIDProductIDKey:@33382, @kIOHIDProductKey:@"OE909",
        @kIOHIDTransportKey:@"Bluetooth Low Energy", @kIOHIDReportDescriptorKey:[NSData dataWithBytes:desc length:sizeof desc] };
    id v = fake[(__bridge NSString *)key];
    return v ? (__bridge CFTypeRef)v : real;
}
INTERPOSE(getProperty, IOHIDDeviceGetProperty)

static void send(uint8_t buttons) {
    if (!report) { say(@"   nobody reads the mouse"); return; }
    uint8_t r[8] = {3, buttons, 0, 0, 0, 0, 0, 0};
    report(reportContext, kIOReturnSuccess, mouse, kIOHIDReportTypeInput, 3, r, sizeof r);
}
/// A thread keeps the exact gaps. dispatch_after would bunch the steps together.
static NSMutableArray *steps;
static void after(int ms, dispatch_block_t b) { [steps addObject:@[@(ms), b]]; }
static void press(NSString *what, uint8_t bits, int hold) {
    after(1200, ^{ say([@"MOUSE " stringByAppendingString:what]); send(bits); });
    after(hold, ^{ say(@"MOUSE released"); send(0); });
}
static void post(CGEventRef e) { CGEventPost(kCGHIDEventTap, e); CFRelease(e); }
static void play(void) {
    steps = [NSMutableArray array];
    after(5000, ^{ say(@"MOUSE starts"); send(0); });
    press(@"button 4 click", 8, 80);
    press(@"button 5 click", 16, 80);
    press(@"button 4 click", 8, 80);
    press(@"button 5 held for 700 ms", 16, 700);
    press(@"buttons 4 and 5 together", 24, 80);
    after(1200, ^{ say(@"MOUSE button 5 held while the pointer moves"); send(16); });
    for (int i = 0; i < 30; i++) after(12, ^{
        CGEventRef now = CGEventCreate(NULL); CGPoint p = CGEventGetLocation(now); CFRelease(now); p.x += 6;
        CGEventRef e = CGEventCreateMouseEvent(NULL, kCGEventMouseMoved, p, 0); CGEventSetIntegerValueField(e, kCGMouseEventDeltaX, 6); post(e); });
    after(50, ^{ send(0); });
    after(1200, ^{ say(@"MOUSE button 4 held while the wheel turns"); send(8); });
    for (int i = 0; i < 5; i++) after(60, ^{ post(CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, 1)); });
    after(50, ^{ send(0); });
    after(1500, ^{ say(@"MOUSE button 5 down, then disconnect"); send(16); });
    after(100, ^{ say(@"MOUSE disconnects"); removed(removedContext, kIOReturnSuccess, manager, mouse); say(report ? @"   still reading after removal" : @"   reader stopped"); });
    after(2000, ^{ say(@"MOUSE end"); });
    [NSThread detachNewThreadWithBlock:^{
        for (NSArray *step in steps) { usleep([step[0] intValue] * 1000); dispatch_sync(dispatch_get_main_queue(), step[1]); }
    }];
}
static int readers;
/// With this file, the reconnected mouse refuses to open twice.
static IOReturn openDevice(IOHIDDeviceRef d, IOOptionBits options) {
    static int refused;
    if (isMouse(d) && readers && !access("/tmp/openfails", F_OK) && refused < 2) { refused++; say(@"mouse not ready, open refused"); return kIOReturnNotReady; }
    IOReturn result = IOHIDDeviceOpen(d, options);
    if (isMouse(d)) say([NSString stringWithFormat:@"open mouse 0x%x", result]);
    return result;
}
INTERPOSE(openDevice, IOHIDDeviceOpen)
static void registerReport(IOHIDDeviceRef d, uint8_t *buffer, CFIndex length, IOHIDReportCallback callback, void *context) {
    IOHIDDeviceRegisterInputReportCallback(d, buffer, length, callback, context);
    if (!isMouse(d)) return;
    if (callback) mouse = d;
    uint64_t entry = 0; IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(d), &entry);
    say([NSString stringWithFormat:@"mouse entry %llu", entry]);
    report = callback; if (callback) reportContext = context;
    say(callback ? @"helper reads the side buttons" : @"helper stops reading the side buttons");
    static BOOL started; if (callback) readers++;
    /// With this file, wait for the mouse to reconnect before pressing anything.
    if (callback && !started && (readers > 1 || access("/tmp/reconnect", F_OK))) { started = YES; play(); }
}
INTERPOSE(registerReport, IOHIDDeviceRegisterInputReportCallback)
static void registerRemoval(IOHIDManagerRef m, IOHIDDeviceCallback callback, void *context) {
    IOHIDManagerRegisterDeviceRemovalCallback(m, callback, context);
    manager = m; removed = callback; removedContext = context;
}
INTERPOSE(registerRemoval, IOHIDManagerRegisterDeviceRemovalCallback)
__attribute__((constructor)) static void loaded(void) { say(@"test code loaded into the helper"); }
