// Test only, run as root: makes the USB mouse of the test machine disconnect and come back.
#import <Foundation/Foundation.h>
#import <IOKit/IOCFPlugIn.h>
#import <IOKit/hid/IOHIDLib.h>
#import <IOKit/usb/IOUSBLib.h>
#import <IOUSBHost/IOUSBHost.h>
int main(void) { @autoreleasepool {
    io_iterator_t all; IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOHIDDevice"), &all);
    for (io_service_t s; (s = IOIteratorNext(all)); ) {
        NSNumber *page = CFBridgingRelease(IORegistryEntryCreateCFProperty(s, CFSTR(kIOHIDPrimaryUsagePageKey), NULL, 0));
        NSNumber *usage = CFBridgingRelease(IORegistryEntryCreateCFProperty(s, CFSTR(kIOHIDPrimaryUsageKey), NULL, 0));
        uint64_t entry = 0; IORegistryEntryGetRegistryEntryID(s, &entry); io_name_t name; IOObjectGetClass(s, name);
        printf("device %s page %s usage %s entry %llu\n", name, page.stringValue.UTF8String, usage.stringValue.UTF8String, entry);
        if (![page isEqual:@1] || ![usage isEqual:@2]) continue;
        io_service_t up = s;
        while (up && !IOObjectConformsTo(up, "IOUSBHostDevice")) { io_service_t next = 0; IORegistryEntryGetParentEntry(up, kIOServicePlane, &next); up = next; }
        if (!up) { puts("  no USB parent"); continue; }
        IOCFPlugInInterface **plug = NULL; SInt32 score; IOUSBDeviceInterface187 **dev = NULL;
        IOReturn r = IOCreatePlugInInterfaceForService(up, kIOUSBDeviceUserClientTypeID, kIOCFPlugInInterfaceID, &plug, &score);
        if (!r && plug) (*plug)->QueryInterface(plug, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID187), (LPVOID)&dev);
        if (dev) {
            r = (*dev)->USBDeviceOpenSeize(dev); printf("  open 0x%x\n", r);
            r = (*dev)->USBDeviceReEnumerate(dev, 0); printf("  reconnect 0x%x\n", r);
            (*dev)->USBDeviceClose(dev);
            if (!r) return 0;
        } else printf("  no interface 0x%x\n", r);
        NSError *error = nil;
        IOUSBHostDevice *host = [[IOUSBHostDevice alloc] initWithIOService:up options:IOUSBHostObjectInitOptionsDeviceCapture queue:nil error:&error interestHandler:nil];
        printf("  capture %s\n", host ? "ok" : error.description.UTF8String);
        if (host) { [host destroy]; return 0; }
    }
    return 1;
} }
