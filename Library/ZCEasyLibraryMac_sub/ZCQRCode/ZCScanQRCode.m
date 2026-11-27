//
//  ZCScanQRCode.m
//  ZCEasyLibrary
//
//  Created by zac on 2018/7/3.
//  Copyright © 2018年 love_iphone@qq.com. All rights reserved.
//

#import "ZCScanQRCode.h"
#import <AppKit/AppKit.h>
#import <CoreImage/CoreImage.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>

@implementation ZCScanQRCode

+ (void)zc_scanQRCodeOnScreen:(void(^)(NSString *msg, CGRect bounds))block {
    if (!block) {
        return;
    }

    __block SCShareableContent *content = nil;
    dispatch_semaphore_t contentSemaphore = dispatch_semaphore_create(0);
    [SCShareableContent getShareableContentExcludingDesktopWindows:NO
                                              onScreenWindowsOnly:YES
                                               completionHandler:^(SCShareableContent * _Nullable scContent, NSError * _Nullable error) {
        if (error) {
            NSLog(@"[ZCScanQRCode] shareableContent error: %@", error);
        }
        content = scContent;
        dispatch_semaphore_signal(contentSemaphore);
    }];
    dispatch_semaphore_wait(contentSemaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)));

    if (!content) {
        NSLog(@"[ZCScanQRCode] no shareable content");
        return;
    }

    CIDetector *detector = [CIDetector detectorOfType:CIDetectorTypeQRCode
                                              context:nil
                                              options:@{ CIDetectorAccuracy: CIDetectorAccuracyHigh }];

    for (SCDisplay *display in content.displays) {
        @autoreleasepool {
            SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display excludingWindows:@[]];
            SCStreamConfiguration *config = [[SCStreamConfiguration alloc] init];
            // 用原生像素尺寸抓取，提高识别精度（后续按比例映射，抓取分辨率不影响坐标换算）
            size_t pixelWidth  = CGDisplayPixelsWide(display.displayID);
            size_t pixelHeight = CGDisplayPixelsHigh(display.displayID);
            config.width  = pixelWidth  > 0 ? pixelWidth  : display.width;
            config.height = pixelHeight > 0 ? pixelHeight : display.height;
            config.showsCursor = NO;

            __block CGImageRef image = NULL;
            dispatch_semaphore_t captureSemaphore = dispatch_semaphore_create(0);
            [SCScreenshotManager captureImageWithFilter:filter
                                         configuration:config
                                     completionHandler:^(CGImageRef _Nullable capturedImage, NSError * _Nullable error) {
                if (capturedImage) {
                    image = CGImageRetain(capturedImage);
                } else if (error) {
                    NSLog(@"[ZCScanQRCode] capture error: %@", error);
                }
                dispatch_semaphore_signal(captureSemaphore);
            }];
            dispatch_semaphore_wait(captureSemaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)));

            if (!image) {
                continue;
            }

            // 抓取图覆盖整个 display，故 feature.bounds（图内像素、左下原点）占整图的比例
            // 直接对应 display 的比例。按比例映射到目标 NSScreen 的全局点坐标（左下原点），
            // 再乘以 backingScaleFactor —— 与消费方 ScanQRCodeAnimail 的除法相抵消，
            // 结果与抓取分辨率无关，也不受多屏原点偏移影响。
            size_t cw = CGImageGetWidth(image);
            size_t ch = CGImageGetHeight(image);

            NSScreen *targetScreen = nil;
            for (NSScreen *s in [NSScreen screens]) {
                NSNumber *screenNumber = s.deviceDescription[@"NSScreenNumber"];
                if (screenNumber.unsignedIntValue == display.displayID) {
                    targetScreen = s;
                    break;
                }
            }
            CGRect screenFrame = targetScreen ? targetScreen.frame : display.frame;

            NSArray *features = [detector featuresInImage:[CIImage imageWithCGImage:image]];
            CGImageRelease(image);

            CGFloat bsf = [NSScreen mainScreen].backingScaleFactor;

            for (CIQRCodeFeature *feature in features) {
                CGRect b = feature.bounds;
                CGRect out = CGRectZero;
                if (cw > 0 && ch > 0) {
                    CGFloat fx = b.origin.x / (CGFloat)cw;
                    CGFloat fy = b.origin.y / (CGFloat)ch;
                    CGFloat fw = b.size.width / (CGFloat)cw;
                    CGFloat fh = b.size.height / (CGFloat)ch;
                    CGRect globalPt = CGRectMake(screenFrame.origin.x + fx * screenFrame.size.width,
                                                 screenFrame.origin.y + fy * screenFrame.size.height,
                                                 fw * screenFrame.size.width,
                                                 fh * screenFrame.size.height);
                    out = CGRectMake(globalPt.origin.x * bsf, globalPt.origin.y * bsf,
                                     globalPt.size.width * bsf, globalPt.size.height * bsf);
                }
                block(feature.messageString, out);
            }
        }
    }
}

@end
