#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

@interface SBFLockScreenDateView : UIView
@end

@interface SBLockScreenView : UIView
@property (nonatomic, readonly) UIScrollView *scrollView;
@end

@interface SBLockScreenViewController : UIViewController
@property (nonatomic, readonly) SBLockScreenView *lockScreenView;
- (void)activateCamera;
@end

@interface SBLockScreenManager : NSObject
+ (instancetype)sharedInstance;
@property (readonly) BOOL isUILocked;
@property (nonatomic, readonly) SBLockScreenViewController *lockScreenViewController;
- (void)unlockUIFromSource:(int)source withOptions:(id)options;
@end

@interface SBBacklightController : NSObject
+ (instancetype)sharedInstance;
@property (nonatomic, readonly) BOOL screenIsOn;
@end

@interface _UIGlintyStringView : UIView
@end

@interface SBLockScreenSliderView : UIView
@end

@interface SBLockScreenCameraController : UIViewController
@end

@interface SBLockScreenPasscodeView : UIView
@end

@interface SBUIPasscodeLockViewWithKeypad : UIView
@end

static UIPageControl *customPageControl = nil;
static UIImageView *topLockIconView = nil;
static UILabel *pressHomeLabel = nil;
static __weak UIView *gDateView = nil;
static __weak UIViewController *gLockVC = nil;
static BOOL gUnlocking = NO;
static BOOL gPasscodeVisible = NO;
static BOOL gCameraVisible = NO;

static void LSEnsureOverlays(UIView *container);
static void LSRemoveAllOverlays(void);
static void LSSetPasscodeVisible(BOOL visible);
static void LSHideLockScreenSystemUI(BOOL hide);
static BOOL LSIsLockedNow(void);

static UIImage *LSLockIconImage(void) {
    CGSize size = CGSizeMake(12.0, 15.0);
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    [[UIColor whiteColor] setStroke];
    CGContextSetLineWidth(ctx, 1.2);
    UIBezierPath *shackle = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3.0, 1.0, 6.0, 7.0) cornerRadius:3.0];
    [shackle setLineWidth:1.2];
    [shackle stroke];
    UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(1.0, 6.5, 10.0, 7.5) cornerRadius:1.8];
    [[UIColor whiteColor] setFill];
    [body fill];
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

static UIView *LSScreenContainer(UIView *fallback) {
    UIWindow *win = fallback.window;
    if (!win) {
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (w.isKeyWindow) {
                win = w;
                break;
            }
        }
    }
    return win ?: fallback;
}

static BOOL LSIsLockedNow(void) {
    SBLockScreenManager *manager = [%c(SBLockScreenManager) sharedInstance];
    return manager ? manager.isUILocked : NO;
}

static void LSHideLockScreenSystemUI(BOOL hide) {
    UIView *v = gLockVC ? gLockVC.view : nil;
    if (v) {
        v.hidden = hide;
        v.alpha = hide ? 0.0 : 1.0;
    }
    if (gDateView) {
        gDateView.hidden = hide;
        gDateView.alpha = hide ? 0.0 : 1.0;
    }
}

static void LSRemoveAllOverlays(void) {
    if (pressHomeLabel) {
        [pressHomeLabel removeFromSuperview];
        pressHomeLabel = nil;
    }
    if (customPageControl) {
        [customPageControl removeFromSuperview];
        customPageControl = nil;
    }
    if (topLockIconView) {
        [topLockIconView removeFromSuperview];
        topLockIconView = nil;
    }
}

static void LSSetPasscodeVisible(BOOL visible) {
    gPasscodeVisible = visible;
    if (visible) {
        LSRemoveAllOverlays();
    } else if (LSIsLockedNow() && !gCameraVisible && !gUnlocking) {
        UIView *container = nil;
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (w.isKeyWindow) {
                container = w;
                break;
            }
        }
        LSEnsureOverlays(container);
    }
}

static void LSDisableSliderGestures(UIView *view) {
    if (!view) return;
    for (UIGestureRecognizer *g in view.gestureRecognizers) {
        if ([g isKindOfClass:[UIPanGestureRecognizer class]]) {
            g.enabled = NO;
        }
    }
    for (UIView *sub in view.subviews) {
        LSDisableSliderGestures(sub);
    }
}

static void LSEnsureOverlays(UIView *container) {
    if (!container) return;
    if (!LSIsLockedNow() || gUnlocking || gPasscodeVisible || gCameraVisible) {
        LSRemoveAllOverlays();
        if (!LSIsLockedNow() || gUnlocking) {
            LSHideLockScreenSystemUI(YES);
        }
        return;
    }
    if (gDateView) {
        gDateView.hidden = NO;
        gDateView.alpha = 1.0;
    }
    CGFloat w = CGRectGetWidth(container.bounds);
    CGFloat h = CGRectGetHeight(container.bounds);
    CGFloat cx = CGRectGetMidX(container.bounds);
    if (!topLockIconView) {
        topLockIconView = [[UIImageView alloc] initWithImage:LSLockIconImage()];
        topLockIconView.contentMode = UIViewContentModeScaleAspectFit;
        topLockIconView.alpha = 0.95;
    }
    if (topLockIconView.superview != container) {
        [container addSubview:topLockIconView];
    }
    topLockIconView.frame = CGRectMake(cx - 6.0, 2.0, 12.0, 15.0);
    topLockIconView.hidden = NO;
    if (!customPageControl) {
        customPageControl = [[UIPageControl alloc] initWithFrame:CGRectZero];
        customPageControl.numberOfPages = 2;
        customPageControl.currentPage = 0;
        customPageControl.pageIndicatorTintColor = [[UIColor whiteColor] colorWithAlphaComponent:0.35];
        customPageControl.currentPageIndicatorTintColor = [UIColor whiteColor];
        customPageControl.userInteractionEnabled = NO;
    }
    if (customPageControl.superview != container) {
        [container addSubview:customPageControl];
    }
    customPageControl.frame = CGRectMake(cx - 17.0, h - 92.0, 34.0, 20.0);
    customPageControl.hidden = NO;
    if (!pressHomeLabel) {
        pressHomeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        pressHomeLabel.text = @"Нажмите кнопку «Домой», чтобы разблокировать";
        pressHomeLabel.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.85];
        pressHomeLabel.textAlignment = NSTextAlignmentCenter;
        if ([UIFont respondsToSelector:@selector(systemFontOfSize:weight:)]) {
            pressHomeLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
        } else {
            pressHomeLabel.font = [UIFont boldSystemFontOfSize:15.0];
        }
        pressHomeLabel.numberOfLines = 2;
        pressHomeLabel.adjustsFontSizeToFitWidth = YES;
        pressHomeLabel.minimumScaleFactor = 0.7;
    }
    if (pressHomeLabel.superview != container) {
        [container addSubview:pressHomeLabel];
    }
    pressHomeLabel.frame = CGRectMake(8.0, h - 68.0, w - 16.0, 40.0);
    pressHomeLabel.hidden = NO;
}

%hook _UIGlintyStringView

- (void)layoutSubviews {
    %orig;
    self.hidden = YES;
    self.alpha = 0.0;
    self.userInteractionEnabled = NO;
    LSDisableSliderGestures(self.superview);
}

- (void)didMoveToWindow {
    %orig;
    self.hidden = YES;
    self.alpha = 0.0;
    self.userInteractionEnabled = NO;
}

%end

%hook SBLockScreenSliderView

- (void)layoutSubviews {
    %orig;
    self.hidden = YES;
    self.alpha = 0.0;
    self.userInteractionEnabled = NO;
    LSDisableSliderGestures(self);
}

%end

%hook SBLockScreenCameraController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    gCameraVisible = YES;
    LSRemoveAllOverlays();
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    gCameraVisible = YES;
    LSRemoveAllOverlays();
}

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    gCameraVisible = NO;
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    gCameraVisible = NO;
    if (LSIsLockedNow() && !gPasscodeVisible) {
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (w.isKeyWindow) {
                LSEnsureOverlays(w);
                break;
            }
        }
    }
}

%end

%hook SBFLockScreenDateView

- (void)layoutSubviews {
    %orig;
    gDateView = self;
    self.clipsToBounds = NO;
    if (!LSIsLockedNow() || gUnlocking) {
        self.hidden = YES;
        self.alpha = 0.0;
        LSRemoveAllOverlays();
        return;
    }
    self.hidden = NO;
    self.alpha = 1.0;
    UILabel *dateLabel = [self valueForKey:@"_dateLabel"];
    UILabel *timeLabel = [self valueForKey:@"_timeLabel"];
    if (!timeLabel) {
        for (UIView *sub in self.subviews) {
            if ([sub isKindOfClass:[UILabel class]]) {
                UILabel *label = (UILabel *)sub;
                if (label != dateLabel && label.font.pointSize > 30.0) {
                    timeLabel = label;
                    break;
                }
            }
        }
    }
    UILabel *batteryLabel = nil;
    if (dateLabel) {
        NSString *dt = dateLabel.text;
        if (dt && ([dt rangeOfString:@"Заряд"].location != NSNotFound || [dt rangeOfString:@"%"].location != NSNotFound)) {
            batteryLabel = dateLabel;
        }
    }
    if (!batteryLabel) {
        for (UIView *sub in self.subviews) {
            if ([sub isKindOfClass:[UILabel class]]) {
                UILabel *label = (UILabel *)sub;
                if (label == timeLabel) continue;
                NSString *t = label.text;
                if (t && ([t rangeOfString:@"Заряд"].location != NSNotFound || [t rangeOfString:@"%"].location != NSNotFound)) {
                    batteryLabel = label;
                    break;
                }
            }
        }
    }
    if (batteryLabel && dateLabel) {
        CGRect dateRect = [self convertRect:dateLabel.bounds fromView:dateLabel];
        CGRect bf = batteryLabel.frame;
        bf.origin.y = CGRectGetMinY(dateRect);
        bf.origin.x = 0.0;
        bf.size.width = CGRectGetWidth(self.bounds);
        batteryLabel.frame = bf;
        batteryLabel.textAlignment = NSTextAlignmentCenter;
        batteryLabel.hidden = gPasscodeVisible || gCameraVisible || gUnlocking;
    }
    UIView *container = LSScreenContainer(self);
    LSEnsureOverlays(container);
}

%end

%hook SBLockScreenView

- (void)layoutSubviews {
    %orig;
    UIView *container = LSScreenContainer(self);
    LSEnsureOverlays(container);
}

%end

%hook SBLockScreenViewController

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    gLockVC = self;
    LSHideLockScreenSystemUI(YES);
    LSRemoveAllOverlays();
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    LSHideLockScreenSystemUI(YES);
    LSRemoveAllOverlays();
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    gLockVC = self;
    if (LSIsLockedNow()) {
        LSHideLockScreenSystemUI(NO);
    }
}

- (void)activateCamera {
    gCameraVisible = YES;
    LSRemoveAllOverlays();
    %orig;
}

%end

%hook SBLockScreenPasscodeView

- (void)layoutSubviews {
    %orig;
    LSSetPasscodeVisible(self.window != nil && !self.hidden);
}

- (void)didMoveToWindow {
    %orig;
    LSSetPasscodeVisible(self.window != nil && !self.hidden);
}

- (void)willMoveToWindow:(UIWindow *)newWindow {
    %orig;
    if (newWindow == nil) {
        LSSetPasscodeVisible(NO);
    }
}

%end

%hook SBUIPasscodeLockViewWithKeypad

- (void)layoutSubviews {
    %orig;
    LSSetPasscodeVisible(self.window != nil && !self.hidden);
}

- (void)didMoveToWindow {
    %orig;
    LSSetPasscodeVisible(self.window != nil && !self.hidden);
}

- (void)willMoveToWindow:(UIWindow *)newWindow {
    %orig;
    if (newWindow == nil) {
        LSSetPasscodeVisible(NO);
    }
}

%end

%hook SpringBoard

- (void)_menuButtonDown:(id)arg1 {
    SBLockScreenManager *manager = [%c(SBLockScreenManager) sharedInstance];
    SBBacklightController *backlight = [%c(SBBacklightController) sharedInstance];
    BOOL screenOn = backlight ? backlight.screenIsOn : YES;
    if (!gPasscodeVisible && !gCameraVisible && screenOn && manager && manager.isUILocked && !gUnlocking) {
        gUnlocking = YES;
        UIView *view = manager.lockScreenViewController.view;
        [UIView animateWithDuration:0.12 animations:^{
            view.transform = CGAffineTransformMakeScale(0.97, 0.97);
            view.alpha = 0.9;
        } completion:^(BOOL finished) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [manager unlockUIFromSource:0 withOptions:nil];
                LSRemoveAllOverlays();
                LSHideLockScreenSystemUI(YES);
                [UIView animateWithDuration:0.15 animations:^{
                    view.transform = CGAffineTransformIdentity;
                    view.alpha = 1.0;
                } completion:^(BOOL done) {
                    gUnlocking = NO;
                    if (!manager.isUILocked) {
                        LSRemoveAllOverlays();
                        LSHideLockScreenSystemUI(YES);
                    }
                }];
            });
        }];
    }
    %orig;
}

- (void)lockScreenViewControllerDidDismiss:(id)arg1 {
    %orig;
    gUnlocking = NO;
    gPasscodeVisible = NO;
    gCameraVisible = NO;
    LSRemoveAllOverlays();
    LSHideLockScreenSystemUI(YES);
}

- (void)lockScreenViewControllerWillPresent:(id)arg1 {
    %orig;
    gUnlocking = NO;
    gPasscodeVisible = NO;
    gCameraVisible = NO;
    LSRemoveAllOverlays();
    LSHideLockScreenSystemUI(NO);
    UIView *container = nil;
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.isKeyWindow) {
            container = w;
            break;
        }
    }
    LSEnsureOverlays(container);
}

%end
