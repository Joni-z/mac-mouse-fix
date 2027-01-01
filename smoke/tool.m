// Prints the events that reach apps.
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/hid/IOHIDKeys.h>
#import <mach/mach_time.h>
static void say(NSString *s) { printf("%.3f %s\n", CFAbsoluteTimeGetCurrent(), s.UTF8String); fflush(stdout); }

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
int main(int c, char **v) { @autoreleasepool { return logEvents(); } }
