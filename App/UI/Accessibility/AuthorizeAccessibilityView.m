//
// --------------------------------------------------------------------------
// AuthorizeAccessibilityView.m
// Created for Mac Mouse Fix (https://github.com/noah-nuebling/mac-mouse-fix)
// Created by Noah Nuebling in 2019
// Licensed under the MMF License (https://github.com/noah-nuebling/mac-mouse-fix/blob/master/License)
// --------------------------------------------------------------------------
//

/// Bug:
///     [Aug 2025] Paul Romas reports that the 'Open Privacy & Security Settings' link doesn't work under macOS 10.15 Catalina. (message:<AC7FA1E0-0E52-4B41-869F-B85F1AE0A8E8@gmail.com>)
///         TODO: Investigate – Probably also check if it works on macOS 11 Big Sur and other older macOS versions.
///         Note: The link uses the url: `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`

#import "AppDelegate.h"
#import "AuthorizeAccessibilityView.h"
#import "Utility_App.h"
#import "ToastController.h"
#import "MFMessagePort.h"
#import "HelperServices.h"
//#import "CaptureToasts.h" 
#import "Mac_Mouse_Fix-Swift.h"
#import "Localization.h"

@interface AuthorizeAccessibilityView ()

@property (weak) IBOutlet Hyperlink *openSettingsLink;
@property (weak) IBOutlet NSTextField *permissionTitle;
@property (weak) IBOutlet NSTextField *permissionHint;
@property (weak) IBOutlet NSTextField *permissionStep;
@property (weak) IBOutlet NSButton *cancelButton;
@property (weak) IBOutlet NSLayoutConstraint *cancelButtonCenter;
@property (weak) NSButton *restartButton;

@end

@implementation AuthorizeAccessibilityView

AuthorizeAccessibilityView *_accViewController;
static BOOL _restarting;

+ (void)load {
//    [self performSelector:@selector(addAccViewToWindow) withObject:NULL afterDelay:0.5];
//    [self performSelector:@selector(removeAccViewFromWindow) withObject:NULL afterDelay:3];
    
    
//    NSArray *windows = NSApplication.sharedApplication.windows;
//    NSWindow *prefWindow;
//    for (NSWindow *w in windows) {
//        if ([w.className isEqualToString:@"NSPrefWindow"]) {
//            prefWindow = w;
//        }
//    }
//
//    NSView *accView;
//    for (NSView *v in prefWindow.contentView.subviews) {
//        if ([v.identifier isEqualToString:@"accView"]) {
//            accView = v;
//        }
//    }
//
//    _accViewController = [[AuthorizeAccessibilityView alloc] initWithNibName:@"AuthorizeAccessibilityView" bundle:[NSBundle bundleForClass:[self class]]];
//    accView = _accViewController.view;
//    [prefWindow.contentView addSubview:accView];
//
//    accView.hidden = YES;
//
//    DDLogInfo("subviews: %@", prefWindow.contentView.subviews);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    
    if (@available(macOS 27.3, *)) {
        BOOL chinese = [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"zh"];
        self.permissionTitle.stringValue = chinese ? @"为 Mac Mouse Fix Helper 授权" : @"Grant access to Mac Mouse Fix Helper";
        self.openSettingsLink.stringValue = chinese ? @"打开“系统设置” > “隐私与安全”" : @"Open System Settings › Privacy & Security";

        NSButton *restart = [NSButton buttonWithTitle:chinese ? @"已授权，重新启动助手" : @"I've allowed it, restart the helper"
                                              target:self action:@selector(restartHelper:)];
        restart.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:restart];
        self.restartButton = restart;
        self.cancelButton.enabled = restart.enabled = !_restarting;
        self.cancelButtonCenter.active = NO;
        [NSLayoutConstraint activateConstraints:@[
            [self.cancelButton.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:30],
            [restart.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-30],
            [restart.centerYAnchor constraintEqualToAnchor:self.cancelButton.centerYAnchor],
        ]];
    } else if (@available(macOS 13.0, *)) { } else {
        self.openSettingsLink.stringValue = MFLocalizedString(
            @"accessibility.settings-link.pre-ventura",
            @"Will be used in a context like this: \n"
            "   1. Open 'Security & Privacy' Preferences\n"
            "   2. Switch on 'Mac Mouse Fix Helper'\n"
            "\n"
            "Background info: 'System Preferences' were renamed to 'System Settings' in macOS Ventura. The translation for Ventura and later is defined by 46z-Nd-nh4.title and other entries in AuthorizeAccessibilityView. This here is the string for earlier versions."
        );
    }
}

- (void)updatePermissionStep {
    NSNumber *needsMonitoring = (NSNumber *)[MFMessagePort sendMessage:@"needsInputMonitoring" withPayload:nil waitForReply:YES];
    BOOL chinese = [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"zh"];
    if (needsMonitoring.boolValue) {
        self.permissionHint.stringValue = chinese
            ? @"已允许助手控制整台 Mac。\n还需在“输入监控”中允许助手读取鼠标按键。"
            : @"System protections override is enabled.\nAllow the helper to read mouse buttons in Input Monitoring.";
        self.permissionStep.stringValue = chinese ? @"在“输入监控”中打开 Mac Mouse Fix Helper。" : @"Enable Mac Mouse Fix Helper in Input Monitoring.";
    } else {
        self.permissionHint.stringValue = chinese
            ? @"在“系统与App保护覆盖”中点“＋”，从“最近请求”中选助手。\n打开“控制整台Mac和所有App”。"
            : @"In System & App Protection Override, click + and select the helper.\nChoose Override System Protections.";
        self.permissionStep.stringValue = chinese ? @"点“允许系统与App保护覆盖”，再开启“输入监控”。" : @"Confirm, then enable Input Monitoring.";
    }
}

- (void)restartHelper:(NSButton *)sender {
    [AuthorizeAccessibilityView restartHelperAfterGrantWithDelay:0];
}

+ (void)restartHelperAfterGrantWithDelay:(double)delay {
    /// Both the helper's poll and the user can request the same restart on the main thread.
    if (_restarting) return;
    NSTimeInterval doubleClickInterval = NSEvent.doubleClickInterval;
    _restarting = YES;
    _accViewController.cancelButton.enabled = NO;
    _accViewController.restartButton.enabled = NO;
    [HelperServices restartHelperWithDelay:delay onComplete:^(NSError *error) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(doubleClickInterval * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            _restarting = NO;
            _accViewController.cancelButton.enabled = YES;
            _accViewController.restartButton.enabled = YES;
            if (error) [NSApp presentError:error];
        });
    }];
}

- (IBAction)AuthorizeButton:(NSButton *)sender {
    
    /// This is defined in IB instead now. 
    
    assert(false);
    
    DDLogInfo("AuthorizeButton clicked");
    
    /// Open privacy prefpane
    
    NSString* urlString = @"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility";
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:urlString]];
}
- (IBAction)cancelButton:(NSButton *)sender {
    if (_restarting) return;
    /// Reopening the app while the helper waits seeds the switch with its running state.
    [EnabledState.shared disable];
    [AuthorizeAccessibilityView remove];
}

+ (void)add {
    
    DDLogInfo("adding AuthorizeAccessibilityView");
  
    ///
    /// New sheet method
    ///
    
    dispatch_async(dispatch_get_main_queue(), ^{ /// Remove just don't work sometimes when we don't dispatch to mainQueue. Also dispatching add to be safe.
        
        if (_accViewController == nil) {
            _accViewController = [[AuthorizeAccessibilityView alloc] initWithNibName:@"AuthorizeAccessibilityView" bundle:[NSBundle bundleForClass:[self class]]];
        }
        if (@available(macOS 27.3, *)) {
            /// A fresh helper can still be missing one grant while this sheet is already open.
            [_accViewController loadViewIfNeeded];
            [_accViewController updatePermissionStep];
        }
        if ([MainAppState.shared.tabViewController.presentedViewControllers containsObject:_accViewController]) return;
        [MainAppState.shared.tabViewController presentViewControllerAsSheet:_accViewController];
    });
    
    ///
    /// Old overlay method for MMF 2.0
    ///
    
//    NSView *mainView = AppDelegate.mainWindow.contentView;
//
//    NSView *baseView;
//    for (NSView *v in mainView.subviews) {
//        if ([v.identifier isEqualToString:@"baseView"]) {
//            baseView = v;
//        }
//    }
//    NSView *accView;
//    for (NSView *v in mainView.subviews) {
//        if ([v.identifier isEqualToString:@"accView"]) {
//            accView = v;
//        }
//    }
//    if (accView == NULL) {
//        _accViewController = [[AuthorizeAccessibilityView alloc] initWithNibName:@"AuthorizeAccessibilityView" bundle:[NSBundle bundleForClass:[self class]]];
//        accView = _accViewController.view;
//        [mainView addSubview:accView];
//        accView.alphaValue = 0;
//        accView.hidden = YES;
//        /// Center in superview
////        mainView.translatesAutoresizingMaskIntoConstraints = NO;
//        accView.translatesAutoresizingMaskIntoConstraints = NO;
//        DDLogInfo("mainView frame: %@, accView frame: %@", [NSValue valueWithRect:mainView.frame], [NSValue valueWithRect:accView.frame]);
//        [mainView addConstraints:@[
//            [NSLayoutConstraint constraintWithItem:mainView
//                                         attribute:NSLayoutAttributeCenterX
//                                         relatedBy:NSLayoutRelationEqual
//                                            toItem:accView
//                                         attribute:NSLayoutAttributeCenterX
//                                        multiplier:1
//                                          constant:0],
//            [NSLayoutConstraint constraintWithItem:mainView
//                                         attribute:NSLayoutAttributeCenterY
//                                         relatedBy:NSLayoutRelationEqual
//                                            toItem:accView
//                                         attribute:NSLayoutAttributeCenterY
//                                        multiplier:1
//                                          constant:0],
//        ]];
//        [mainView layout];
//        DDLogInfo("mainView frame: %@, accView frame: %@", [NSValue valueWithRect:mainView.frame], [NSValue valueWithRect:accView.frame]);
//    }
//
//    [NSAnimationContext beginGrouping];
//    [[NSAnimationContext currentContext] setDuration:0.3];
//    baseView.animator.alphaValue = 0;
//    baseView.hidden = YES;
//    accView.animator.alphaValue = 1;
//    accView.hidden = NO;
//    [NSAnimationContext endGrouping];
}

+ (void)remove {
    
    DDLogInfo("Removing AuthorizeAccessibilityView");
    
    ///
    /// New sheet method
    ///
    
    dispatch_async(dispatch_get_main_queue(), ^{
        
        if (_accViewController == nil) return;
        if (![MainAppState.shared.tabViewController.presentedViewControllers containsObject:_accViewController]) return;
        
        [MainAppState.shared.tabViewController dismissViewController:_accViewController];
    });
    
    ///
    /// Old overlay method for MMF 2.0
    ///
    
//    NSView *mainView = AppDelegate.mainWindow.contentView;
//
//    NSView *baseView;
//    for (NSView *v in mainView.subviews) {
//        if ([v.identifier isEqualToString:@"baseView"]) {
//            baseView = v;
//        }
//    }
//    int i = 0;
//    NSView *accView;
//    for (NSView *v in mainView.subviews) {
//        if ([v.identifier isEqualToString:@"accView"]) {
//            accView = v;
//            i++;
//        }
//    }
//
//    if (accView) {
//        [accView removeFromSuperview];
//
//        [NSAnimationContext beginGrouping];
//        [NSAnimationContext.currentContext setDuration:0.3];
//        [NSAnimationContext.currentContext setCompletionHandler:^{
////            NSAttributedString *message = [[NSAttributedString alloc] initWithString:@"Welcome to Mac Mouse Fix!"];
////            [ToastController attachNotificationWithMessage:message toWindow:AppDelegate.mainWindow forDuration:-1];
//            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.0), dispatch_get_main_queue(), ^{
//                // v This usually fails because the remote message port can't be created
//                //      I think it happens because the helper kills itself after gaining accessibility access and is restarted by launchd too slowly. Weirdly, I think I remember that this used to work.
//                NSSet *capturedButtons = [RemapTableUtility getCapturedButtons];
//                [CaptureToasts showButtonCaptureToastWithBeforeSet:NSSet.set afterSet:capturedButtons];
////                NSAttributedString *message = [[NSAttributedString alloc] initWithString:@"Mac Mouse Fix will stay enabled after you restart your Mac"];
////                [ToastController attachNotificationWithMessage:message toWindow:AppDelegate.mainWindow forDuration:-1];
//            });
//        }];
//        baseView.animator.alphaValue = 1;
//        baseView.hidden = NO;
//        accView.animator.alphaValue = 0;
//        accView.hidden = YES;
//        [NSAnimationContext endGrouping];
//    }
}

@end
