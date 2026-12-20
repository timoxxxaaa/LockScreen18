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

@interface SBLockScreenPasscodeView : UIView
@end

@interface SBUIPasscodeLockViewWithKeypad : UIView
@end

@interface LSTimerTarget : NSObject
- (void)tick;
@end

static UIPageControl *customPageControl = nil;
static UIImageView *topLockIconView = nil;
static UILabel *pressHomeLabel = nil;
static UILabel *chargeLabel = nil;
static LSTimerTarget *gTimerTarget = nil;
static __weak UIView *gDateView = nil;
static __weak UIViewController *gLockVC = nil;
static BOOL gChargingTimerStarted = NO;
static BOOL gUnlocking = NO;
static BOOL gPasscodeVisible = NO;

static void LSUpdateCharge(void);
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

static void LSUpdateCharge(void) {
    UIDevice *dev = [UIDevice currentDevice];
    dev.batteryMonitoringEnabled = YES;
    float level = dev.batteryLevel * 100.0f;
    if (level < 0) level = 0;
    if (chargeLabel) {
        chargeLabel.text = [NSString stringWithFormat:@"Заряд: %.0f%%", level];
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
    if (chargeLabel) {
        [chargeLabel removeFromSuperview];
        chargeLabel = nil;
    }
}

static void LSSetPasscodeVisible(BOOL visible) {
    gPasscodeVisible = visible;
    BOOL hideBottom = visible || gUnlocking;
    if (pressHomeLabel) pressHomeLabel.hidden = hideBottom;
    if (customPageControl) customPageControl.hidden = hideBottom;
    if (chargeLabel) chargeLabel.hidden = hideBottom;
}

static void LSEnsureOverlays(UIView *container) {
    if (!container) return;
    if (!LSIsLockedNow() || gUnlocking) {
        LSRemoveAllOverlays();
        LSHideLockScreenSystemUI(YES);
        return;
    }
    if (gDateView) {
        gDateView.hidden = NO;
        gDateView.alpha = 1.0;
    }
    CGFloat w = CGRectGetWidth(container.bounds);
    CGFloat h = CGRectGetHeight(container.bounds);
    CGFloat cx = CGRectGetMidX(container.bounds);
    BOOL hideBottom = gPasscodeVisible || gUnlocking;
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
    customPageControl.hidden = hideBottom;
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
    pressHomeLabel.hidden = hideBottom;
    if (!gChargingTimerStarted) {
        gChargingTimerStarted = YES;
        if (!gTimerTarget) {
            gTimerTarget = [[LSTimerTarget alloc] init];
        }
        [NSTimer scheduledTimerWithTimeInterval:1.0
                                         target:gTimerTarget
                                       selector:@selector(tick)
                                       userInfo:nil
                                        repeats:YES];
    }
}

@implementation LSTimerTarget
- (void)tick {
    if (!LSIsLockedNow() || gUnlocking || gPasscodeVisible) return;
    LSUpdateCharge();
}
@end

%hook SBFLockScreenDateView

- (void)layoutSubviews {
    %orig;
    gDateView = self;
    if (!LSIsLockedNow() || gUnlocking) {
        self.hidden = YES;
        self.alpha = 0.0;
        LSRemoveAllOverlays();
        return;
    }
    self.hidden = NO;
    self.alpha = 1.0;
    UILabel *dateLabel = [self valueForKey:@"_dateLabel"];
    UILabel *timeLabel = nil;
    for (UIView *sub in self.subviews) {
        if ([sub isKindOfClass:[UILabel class]]) {
            UILabel *label = (UILabel *)sub;
            if (label != dateLabel && label != chargeLabel && label.font.pointSize > 40.0) {
                timeLabel = label;
            }
        }
    }
    if (!timeLabel) {
        timeLabel = [self valueForKey:@"_timeLabel"];
    }
    if (!chargeLabel) {
        chargeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        chargeLabel.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.85];
        chargeLabel.textAlignment = NSTextAlignmentCenter;
        if ([UIFont respondsToSelector:@selector(systemFontOfSize:weight:)]) {
            chargeLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
        } else {
            chargeLabel.font = [UIFont boldSystemFontOfSize:14.0];
        }
        chargeLabel.text = @"Заряд: --%";
        [self addSubview:chargeLabel];
    }
    if (chargeLabel.superview != self) {
        [self addSubview:chargeLabel];
    }
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat y = 140.0;
    if (timeLabel) {
        CGRect timeRect = [timeLabel convertRect:timeLabel.bounds toView:self];
        y = CGRectGetMaxY(timeRect) + 10.0;
    } else if (dateLabel) {
        CGRect dateRect = [dateLabel convertRect:dateLabel.bounds toView:self];
        y = CGRectGetMaxY(dateRect) + 6.0;
    }
    chargeLabel.frame = CGRectMake(0.0, y, w, 18.0);
    chargeLabel.hidden = gPasscodeVisible || gUnlocking;
    LSUpdateCharge();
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
    if (!gPasscodeVisible && screenOn && manager && manager.isUILocked && !gUnlocking) {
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
    LSRemoveAllOverlays();
    LSHideLockScreenSystemUI(YES);
}

- (void)lockScreenViewControllerWillPresent:(id)arg1 {
    %orig;
    gUnlocking = NO;
    gPasscodeVisible = NO;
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
