//
//  ZCScreenCapture.m
//  auth
//
//  Created by wzc on 2020/6/17.
//  Copyright © 2020 wzc. All rights reserved.
//

#import "ZCScreenCapture.h"
#import <AppKit/AppKit.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <math.h>

@implementation ZCScreenCapture

/// 是否有 屏幕录制权限
+ (BOOL)canRecordScreen {
    if (@available(macOS 10.15, *)) {
        CFArrayRef windowList = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID);
        NSUInteger numberOfWindows = CFArrayGetCount(windowList);
        NSUInteger numberOfWindowsWithName = 0;
        for (int idx = 0; idx < numberOfWindows; idx++) {
            NSDictionary *windowInfo = (NSDictionary *)CFArrayGetValueAtIndex(windowList, idx);
            NSString *windowName = windowInfo[(id)kCGWindowName];
            if (windowName) {
                numberOfWindowsWithName++;
            } else {
                //no kCGWindowName detected -> not enabled
                break; //breaking early, numberOfWindowsWithName not increased
            }

        }
        CFRelease(windowList);
        return numberOfWindows == numberOfWindowsWithName;
    }
    return YES;
}

/// 获取 屏幕录制权限
+ (void)requestScreenRecordingAuth {
    [self screenCaptureWithRect:CGRectMake(0, 0, 1, 1)];
}


/// 获取 整个屏幕截屏
+ (NSImage *)screenCapture {
    CGRect mainRect = CGDisplayBounds(CGMainDisplayID());
    return [self screenCaptureWithRect:mainRect];
}

/// 获取 指定位置屏幕截屏
+ (NSImage *)screenCaptureWithRect:(CGRect)rect {
    if (rect.size.width <= 0 || rect.size.height <= 0) {
        return nil;
    }

    SCShareableContent *content = [self shareableContentSync];
    if (!content) {
        return nil;
    }

    SCDisplay *display = [self mainDisplayInContent:content];
    if (!display) {
        return nil;
    }

    CGFloat scale = [self scaleForDisplay:display];

    // rect 为全局坐标，转换为相对该 display 的局部坐标
    CGRect localRect = CGRectMake(rect.origin.x - display.frame.origin.x,
                                  rect.origin.y - display.frame.origin.y,
                                  rect.size.width,
                                  rect.size.height);

    SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display excludingWindows:@[]];
    SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];
    config.sourceRect = localRect;
    config.width  = (size_t)MAX(1, llround(localRect.size.width  * scale));
    config.height = (size_t)MAX(1, llround(localRect.size.height * scale));
    config.showsCursor = NO;

    CGImageRef imageRef = [self captureSyncWithFilter:filter configuration:config];
    if (!imageRef) {
        return nil;
    }
    NSImage *image = [[NSImage alloc] initWithCGImage:imageRef size:NSZeroSize];
    CGImageRelease(imageRef);
    return image;
}

/// 获取指定窗口名的截屏
+ (NSImage *)screenCaptureWithWindowName:(NSString *)windowName {
    if (windowName.length == 0) {
        return nil;
    }

    SCShareableContent *content = [self shareableContentSync];
    if (!content) {
        return nil;
    }

    SCWindow *target = nil;
    for (SCWindow *window in content.windows) {
        if (!window.isOnScreen) { continue; }
        if (window.windowLayer != 0) { continue; }
        if (window.frame.size.width <= 10 || window.frame.size.height <= 10) { continue; }
        NSString *ownerName = window.owningApplication.applicationName;
        if ([ownerName isEqualToString:windowName]) {
            target = window;
            break;
        }
    }
    if (!target) {
        return nil;
    }

    CGFloat scale = 1.0;
    SCDisplay *mainDisplay = [self mainDisplayInContent:content];
    if (mainDisplay) {
        scale = [self scaleForDisplay:mainDisplay];
    }

    SCContentFilter *filter = [[SCContentFilter alloc] initWithDesktopIndependentWindow:target];
    SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];
    config.width  = (size_t)MAX(1, llround(target.frame.size.width  * scale));
    config.height = (size_t)MAX(1, llround(target.frame.size.height * scale));
    config.showsCursor = NO;

    CGImageRef imageRef = [self captureSyncWithFilter:filter configuration:config];
    if (!imageRef) {
        return nil;
    }
    NSImage *image = [[NSImage alloc] initWithCGImage:imageRef size:NSZeroSize];
    CGImageRelease(imageRef);
    return image;
}

#pragma mark - ScreenCaptureKit 同步桥接

+ (SCShareableContent *)shareableContentSync {
    __block SCShareableContent *content = nil;
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    [SCShareableContent getShareableContentExcludingDesktopWindows:NO
                                              onScreenWindowsOnly:YES
                                               completionHandler:^(SCShareableContent * _Nullable scContent, NSError * _Nullable error) {
        if (error) {
            NSLog(@"[ZCScreenCapture] shareableContent error: %@", error);
        }
        content = scContent;
        dispatch_semaphore_signal(semaphore);
    }];
    dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)));
    return content;
}

+ (CGImageRef)captureSyncWithFilter:(SCContentFilter *)filter configuration:(SCStreamConfiguration *)config {
    __block CGImageRef result = NULL;
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    [SCScreenshotManager captureImageWithFilter:filter
                                 configuration:config
                             completionHandler:^(CGImageRef _Nullable image, NSError * _Nullable error) {
        if (image) {
            result = CGImageRetain(image);
        } else if (error) {
            NSLog(@"[ZCScreenCapture] capture error: %@", error);
        }
        dispatch_semaphore_signal(semaphore);
    }];
    dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)));
    return result;
}

+ (SCDisplay *)mainDisplayInContent:(SCShareableContent *)content {
    CGDirectDisplayID mainID = CGMainDisplayID();
    for (SCDisplay *display in content.displays) {
        if (display.displayID == mainID) {
            return display;
        }
    }
    return content.displays.firstObject;
}

+ (CGFloat)scaleForDisplay:(SCDisplay *)display {
    if (display.frame.size.width > 0) {
        return (CGFloat)display.width / display.frame.size.width;
    }
    return 1.0;
}

@end
