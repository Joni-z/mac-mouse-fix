// tool mouse <scenario> | tool log
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/hid/IOHIDKeys.h>
#import <mach/mach_time.h>
typedef struct __IOHIDUserDevice *IOHIDUserDeviceRef;
extern IOHIDUserDeviceRef IOHIDUserDeviceCreateWithProperties(CFAllocatorRef, CFDictionaryRef, IOOptionBits);
extern IOReturn IOHIDUserDeviceHandleReportWithTimeStamp(IOHIDUserDeviceRef, uint64_t, const uint8_t *, CFIndex);

static const uint8_t desc[] = {
    0x05,0x01,0x09,0x02,0xA1,0x01,0x85,0x03,0x09,0x01,0xA1,0x00,0x05,0x09,0x19,0x01,
    0x29,0x03,0x15,0x00,0x25,0x01,0x75,0x01,0x95,0x05,0x81,0x02,0x75,0x03,0x95,0x01,
    0x81,0x01,0x05,0x01,0x09,0x30,0x09,0x31,0x16,0x01,0x80,0x26,0xFF,0x7F,0x75,0x10,
    0x95,0x02,0x81,0x06,0x09,0x38,0x15,0x81,0x25,0x7F,0x75,0x08,0x95,0x01,0x81,0x06,
    0x05,0x0C,0x0A,0x38,0x02,0x95,0x01,0x75,0x08,0x81,0x06,0xC0,0xC0,0x06,0x01,0xFF,
    0x09,0x01,0xA1,0x01,0x85,0x05,0x09,0x05,0x15,0x00,0x26,0xFF,0x00,0x75,0x08,0x95,
    0x04,0xB1,0x02,0xC0,
};
static void say(NSString *s) { printf("%.3f %s\n", CFAbsoluteTimeGetCurrent(), s.UTF8String); fflush(stdout); }

static IOHIDUserDeviceRef dev;
static void send(uint8_t buttons, int16_t dx, int16_t dy) {
    uint8_t r[8] = {3, buttons, dx & 0xFF, (dx >> 8) & 0xFF, dy & 0xFF, (dy >> 8) & 0xFF, 0, 0};
    IOReturn e = IOHIDUserDeviceHandleReportWithTimeStamp(dev, mach_absolute_time(), r, sizeof r);
    if (e) say([NSString stringWithFormat:@"report failed 0x%x", e]);
}
static void ms(int n) { CFRunLoopRunInMode(kCFRunLoopDefaultMode, n / 1000.0, false); }
static void press(NSString *what, uint8_t bit, int hold) {
    say([@"MOUSE " stringByAppendingString:what]); send(bit, 0, 0); ms(hold); send(0, 0, 0);
}

static int mouse(void) {
    NSDictionary *p = @{ @kIOHIDVendorIDKey: @9354, @kIOHIDProductIDKey: @33382, @kIOHIDProductKey: @"OE909",
        @kIOHIDTransportKey: @"Bluetooth Low Energy", @kIOHIDReportDescriptorKey: [NSData dataWithBytes:desc length:sizeof desc],
        @kIOHIDPrimaryUsagePageKey: @1, @kIOHIDPrimaryUsageKey: @2, @kIOHIDSerialNumberKey: @"smoke" };
    dev = IOHIDUserDeviceCreateWithProperties(NULL, (__bridge CFDictionaryRef)p, 0);
    if (!dev) { say(@"cannot create the simulated mouse"); return 2; }
    say(@"MOUSE connected"); ms(4000);
    for (int i = 0; i < 10; i++) { send(0, 2, 1); ms(15); }
    ms(500);
    press(@"button 4 click", 8, 80); ms(1000);
    press(@"button 5 click", 16, 80); ms(1000);
    press(@"left click for comparison", 1, 60); ms(1000);
    press(@"middle click for comparison", 4, 60); ms(1000);
    press(@"button 5 held for 700 ms", 16, 700); ms(1000);
    say(@"MOUSE button 4 held while moving"); send(8, 0, 0); ms(60);
    for (int i = 0; i < 40; i++) { send(8, 6, 0); ms(10); }
    send(0, 0, 0); ms(1000);
    say(@"MOUSE buttons 4 and 5 together"); send(8, 0, 0); ms(60); send(24, 0, 0); ms(60); send(8, 0, 0); ms(60); send(0, 0, 0); ms(1000);
    say(@"MOUSE button 5 down, then disconnect"); send(16, 0, 0); ms(100);
    CFRelease(dev); dev = NULL;
    say(@"MOUSE disconnected"); ms(2000);
    return 0;
}

static CGEventRef cb(CGEventTapProxy p, CGEventType t, CGEventRef e, void *u) {
    if (t == kCGEventKeyDown || t == kCGEventKeyUp)
        say([NSString stringWithFormat:@"   APP key %@ code %lld", t == kCGEventKeyDown ? @"down" : @"up", CGEventGetIntegerValueField(e, kCGKeyboardEventKeycode)]);
    else if (t == kCGEventMouseMoved || t == kCGEventOtherMouseDragged) {
        static int n; if (n++ % 20 == 0) say([NSString stringWithFormat:@"   APP move/drag type %d sender %lld", t, CGEventGetIntegerValueField(e, 87)]);
    } else
        say([NSString stringWithFormat:@"   APP event type %d button %lld sender %lld", t, CGEventGetIntegerValueField(e, kCGMouseEventButtonNumber) + 1, CGEventGetIntegerValueField(e, 87)]);
    return e;
}
static int logEvents(void) {
    CFMachPortRef tap = CGEventTapCreate(kCGSessionEventTap, kCGTailAppendEventTap, kCGEventTapOptionListenOnly, 0xFFFFFFFFULL, cb, NULL);
    if (!tap) { say(@"cannot listen for events"); return 2; }
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(NULL, tap, 0), kCFRunLoopCommonModes);
    say(@"listening"); CFRunLoopRun(); return 0;
}
int main(int c, char **v) { @autoreleasepool { return c > 1 && !strcmp(v[1], "log") ? logEvents() : mouse(); } }
