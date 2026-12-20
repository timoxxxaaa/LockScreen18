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
static void LSSetOverlaysHidden(BOOL hidden);
static void LSSetPasscodeVisible(BOOL visible);
static void LSHideLockScreenSystemUI(BOOL hide);
static BOOL LSIsLockedNow(void);
static void LSDisableSlider(UIView *view);
static void LSRepositionBatteryInView(UIView *root, UIView *dateView);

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

static void LSSetOverlaysHidden(BOOL hidden) {
    if (pressHomeLabel) pressHomeLabel.hidden = hidden;
    if (customPageControl) customPageControl.hidden = hidden;
    if (topLockIconView) topLockIconView.hidden = hidden;
}

static void LSSetPasscodeVisible(BOOL visible) {
    gPasscodeVisible = visible;
    if (visible) {
        LSSetOverlaysHidden(YES);
    } else if (LSIsLockedNow() && !gCameraVisible && !gUnlocking) {
        UIView *container = nil;
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (w.isKeyWindow) {
                container = w;
                break;
            }
        }
        LSEnsureOverlays(container);
        LSSetOverlaysHidden(NO);
    }
}

static void LSDisableSlider(UIView *view) {
    if (!view) return;
    view.userInteractionEnabled = NO;
    for (UIGestureRecognizer *g in view.gestureRecognizers) {
        if ([g isKindOfClass:[UIPanGestureRecognizer class]] || [g isKindOfClass:[UITapGestureRecognizer class]]) {
            g.enabled = NO;
        }
    }
    for (UIView *sub in view.subviews) {
        LSDisableSlider(sub);
    }
}

static UILabel *LSFindBatteryLabel(UIView *root, UIView *timeLabel, UIView *dateLabel) {
    if (!root) return nil;
    for (UIView *sub in root.subviews) {
        if ([sub isKindOfClass:[UILabel class]]) {
            UILabel *label = (UILabel *)sub;
            if (label != timeLabel && label != dateLabel) {
                NSString *t = label.text;
                if (t && ([t rangeOfString:@"Заряд"].location != NSNotFound || [t rangeOfString:@"%"].location != NSNotFound)) {
                    return label;
                }
            }
        }
        UILabel *found = LSFindBatteryLabel(sub, timeLabel, dateLabel);
        if (found) return found;
    }
    return nil;
}

static void LSRepositionBatteryInView(UIView *root, UIView *dateView) {
    if (!dateView) return;
    UILabel *dateLabel = nil;
    if ([dateView respondsToSelector:NSSelectorFromString(@"_dateLabel")]) {
        dateLabel = [dateView valueForKey:@"_dateLabel"];
    }
    UILabel *timeLabel = nil;
    if ([dateView respondsToSelector:NSSelectorFromString(@"_timeLabel")]) {
        timeLabel = [dateView valueForKey:@"_timeLabel"];
    }
    if (!dateLabel && !timeLabel) {
        for (UIView *sub in dateView.subviews) {
            if ([sub isKindOfClass:[UILabel class]]) {
                UILabel *label = (UILabel *)sub;
                NSString *t = label.text;
                if (t && ([t rangeOfString:@"Заряд"].location != NSNotFound || [t rangeOfString:@"%"].location != NSNotFound)) {
                    continue;
                }
                if (label.font.pointSize > 30.0) timeLabel = label;
                else if (!dateLabel) dateLabel = label;
            }
        }
    }
    UILabel *battery = LSFindBatteryLabel(root, timeLabel, dateLabel);
    if (!battery || battery.hidden) return;
    if (dateLabel) {
        CGPoint dateCenter = [dateLabel.superview convertPoint:dateLabel.center toView:battery.superview];
        CGPoint bc = battery.center;
        bc.y = dateCenter.y;
        battery.center = bc;
        battery.transform = CGAffineTransformIdentity;
    } else if (timeLabel) {
        CGRect timeRect = [root convertRect:timeLabel.bounds fromView:timeLabel];
        CGPoint bc = battery.center;
        bc.y = CGRectGetMaxY(timeRect) + 10.0;
        battery.center = bc;
    }
    battery.hidden = gPasscodeVisible || gCameraVisible || gUnlocking;
}

static void LSEnsureOverlays(UIView *container) {
    if (!container) return;
    if (!LSIsLockedNow() || gUnlocking) {
        LSSetOverlaysHidden(YES);
        LSHideLockScreenSystemUI(YES);
        return;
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
    topLockIconView.hidden = gPasscodeVisible || gCameraVisible || gUnlocking;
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
    customPageControl.hidden = gPasscodeVisible || gCameraVisible || gUnlocking;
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
    pressHomeLabel.hidden = gPasscodeVisible || gCameraVisible || gUnlocking;
}

%hook _UIGlintyStringView

- (void)layoutSubviews {
    %orig;
    self.hidden = YES;
    self.alpha = 0.0;
    LSDisableSlider(self);
    LSDisableSlider(self.superview);
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    return nil;
}

%end

%hook SBLockScreenSliderView

- (void)layoutSubviews {
    %orig;
    self.hidden = YES;
    self.alpha = 0.0;
    LSDisableSlider(self);
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    return nil;
}

%end

%hook SBLockScreenCameraController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    gCameraVisible = YES;
    LSSetOverlaysHidden(YES);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    gCameraVisible = YES;
    LSSetOverlaysHidden(YES);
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
                LSSetOverlaysHidden(NO);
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
        LSSetOverlaysHidden(YES);
        return;
    }
    UIView *container = LSScreenContainer(self);
    LSEnsureOverlays(container);
    UIView *root = gLockVC ? gLockVC.view : container;
    LSRepositionBatteryInView(root, self);
}

%end

%hook SBLockScreenView

- (void)layoutSubviews {
    %orig;
    UIView *container = LSScreenContainer(self);
    LSEnsureOverlays(container);
    UIView *root = gLockVC ? gLockVC.view : container;
    LSRepositionBatteryInView(root, gDateView);
}

%end

%hook SBLockScreenViewController

- (void)viewDidLayoutSubviews {
    %orig;
    gLockVC = self;
    UIView *container = LSScreenContainer(self.view);
    LSEnsureOverlays(container);
    LSRepositionBatteryInView(self.view, gDateView);
}

- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    gLockVC = self;
    LSHideLockScreenSystemUI(YES);
    LSSetOverlaysHidden(YES);
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    LSHideLockScreenSystemUI(YES);
    LSSetOverlaysHidden(YES);
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    gLockVC = self;
    if (LSIsLockedNow()) {
        LSHideLockScreenSystemUI(NO);
        UIView *container = LSScreenContainer(self.view);
        LSEnsureOverlays(container);
        LSSetOverlaysHidden(NO);
    }
}

- (void)activateCamera {
    gCameraVisible = YES;
    LSSetOverlaysHidden(YES);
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
                LSSetOverlaysHidden(YES);
                LSHideLockScreenSystemUI(YES);
                [UIView animateWithDuration:0.15 animations:^{
                    view.transform = CGAffineTransformIdentity;
                    view.alpha = 1.0;
                } completion:^(BOOL done) {
                    gUnlocking = NO;
                    if (!manager.isUILocked) {
                        LSSetOverlaysHidden(YES);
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
    LSSetOverlaysHidden(YES);
    LSHideLockScreenSystemUI(YES);
}

- (void)lockScreenViewControllerWillPresent:(id)arg1 {
    %orig;
    gUnlocking = NO;
    gPasscodeVisible = NO;
    gCameraVisible = NO;
    LSHideLockScreenSystemUI(NO);
    UIView *container = nil;
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.isKeyWindow) {
            container = w;
            break;
        }
    }
    LSEnsureOverlays(container);
    LSSetOverlaysHidden(NO);
}

%end
