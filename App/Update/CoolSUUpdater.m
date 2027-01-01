//
// --------------------------------------------------------------------------
// CoolSUUpdater.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2024
// Licensed under MIT
// --------------------------------------------------------------------------
//

#import "CoolSUUpdater.h"

@implementation CoolSUUpdater

- (BOOL)validateMenuItem:(NSMenuItem *)menuItem {
    if (menuItem.action == @selector(checkForUpdates:)) return NO;
    return [super validateMenuItem:menuItem];
}

@end
