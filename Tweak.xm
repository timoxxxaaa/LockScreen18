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
- (void)presentTodayViewAnimated:(BOOL)animated;
@end

@interface SBBacklightController : NSObject
+ (instancetype)sharedInstance;
@property (nonatomic, readonly) BOOL screenIsOn;
@end

@interface _UIGlintyStringView : UIView
@end

@interface SBLockScreenPasscodeView : UIView
@end

@interface SBUIPasscodeLockViewWithKeypad : UIView
@end

@interface LSCameraTarget : NSObject
- (void)tap;
- (void)swipeCamera:(UISwipeGestureRecognizer *)g;
- (void)swipeToday:(UISwipeGestureRecognizer *)g;
@end

@interface LSTimerTarget : NSObject
- (void)tick;
@end

static UIPageControl *customPageControl = nil;
static UIImageView *topLockIconView = nil;
static UILabel *pressHomeLabel = nil;
static UIButton *cameraButton = nil;
static UILabel *chargeLabel = nil;
static LSCameraTarget *gCameraTarget = nil;
static LSTimerTarget *gTimerTarget = nil;
static UISwipeGestureRecognizer *gSwipeCameraRight = nil;
static UISwipeGestureRecognizer *gSwipeCameraUp = nil;
static UISwipeGestureRecognizer *gSwipeTodayLeft = nil;
static BOOL gChargingTimerStarted = NO;
static BOOL gUnlocking = NO;
static BOOL gPasscodeVisible = NO;

static void LSUpdateCharge(void);
static void LSEnsureOverlays(UIView *container);
static void LSSetLockOverlayHidden(BOOL hidden);
static void LSSetPasscodeVisible(BOOL visible);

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

static UIImage *LSCameraIconImage(void) {
    CGSize size = CGSizeMake(18.0, 14.0);
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    [[UIColor whiteColor] setFill];
    UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(1.0, 3.5, 16.0, 9.5) cornerRadius:2.0];
    [body fill];
    UIBezierPath *top = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(5.5, 1.5, 7.0, 3.0) cornerRadius:1.0];
    [top fill];
    CGContextSetBlendMode(ctx, kCGBlendModeClear);
    UIBezierPath *lens = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(7.0, 5.0, 5.0, 5.0)];
    [lens fill];
    UIBezierPath *flash = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(13.5, 5.0, 1.8, 1.8)];
    [flash fill];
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

static void LSUpdateCharge(void) {
    UIDevice *dev = [UIDevice currentDevice];
    dev.batteryMonitoringEnabled = YES;
    float level = dev.batteryLevel * 100.0f;
    if (level < 0) level = 0;
    if (chargeLabel) {
        chargeLabel.text = [NSString stringWithFormat:@"Заряд: %.0f%%", level];
    }
}

static void LSSetPasscodeVisible(BOOL visible) {
    gPasscodeVisible = visible;
    BOOL hideBottom = visible || gUnlocking;
    if (pressHomeLabel) pressHomeLabel.hidden = hideBottom;
    if (customPageControl) customPageControl.hidden = hideBottom;
    if (cameraButton) cameraButton.hidden = hideBottom;
    if (chargeLabel) chargeLabel.hidden = hideBottom;
}

static void LSSetLockOverlayHidden(BOOL hidden) {
    if (pressHomeLabel) pressHomeLabel.hidden = hidden;
    if (customPageControl) customPageControl.hidden = hidden;
    if (topLockIconView) topLockIconView.hidden = hidden;
    if (cameraButton) cameraButton.hidden = hidden;
    if (chargeLabel) chargeLabel.hidden = hidden;
}

static void LSEnsureOverlays(UIView *container) {
    if (!container) return;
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
    topLockIconView.hidden = gUnlocking;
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
    customPageControl.frame = CGRectMake(cx - 30.0, h - 92.0, 34.0, 20.0);
    customPageControl.hidden = hideBottom;
    if (!cameraButton) {
        cameraButton = [UIButton buttonWithType:UIButtonTypeCustom];
        [cameraButton setImage:LSCameraIconImage() forState:UIControlStateNormal];
        cameraButton.alpha = 0.9;
        if (!gCameraTarget) {
            gCameraTarget = [[LSCameraTarget alloc] init];
        }
        [cameraButton addTarget:gCameraTarget action:@selector(tap) forControlEvents:UIControlEventTouchUpInside];
    }
    if (cameraButton.superview != container) {
        [container addSubview:cameraButton];
    }
    cameraButton.frame = CGRectMake(cx + 12.0, h - 93.0, 26.0, 22.0);
    cameraButton.hidden = hideBottom;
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
    if (!gCameraTarget) {
        gCameraTarget = [[LSCameraTarget alloc] init];
    }
    if (!gSwipeCameraRight) {
        gSwipeCameraRight = [[UISwipeGestureRecognizer alloc] initWithTarget:gCameraTarget action:@selector(swipeCamera:)];
        gSwipeCameraRight.direction = UISwipeGestureRecognizerDirectionRight;
    }
    if (!gSwipeCameraUp) {
        gSwipeCameraUp = [[UISwipeGestureRecognizer alloc] initWithTarget:gCameraTarget action:@selector(swipeCamera:)];
        gSwipeCameraUp.direction = UISwipeGestureRecognizerDirectionUp;
    }
    if (!gSwipeTodayLeft) {
        gSwipeTodayLeft = [[UISwipeGestureRecognizer alloc] initWithTarget:gCameraTarget action:@selector(swipeToday:)];
        gSwipeTodayLeft.direction = UISwipeGestureRecognizerDirectionLeft;
    }
    if (gSwipeCameraRight.view != container) {
        [container addGestureRecognizer:gSwipeCameraRight];
    }
    if (gSwipeCameraUp.view != container) {
        [container addGestureRecognizer:gSwipeCameraUp];
    }
    if (gSwipeTodayLeft.view != container) {
        [container addGestureRecognizer:gSwipeTodayLeft];
    }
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

@implementation LSCameraTarget
- (void)tap {
    if (gPasscodeVisible || gUnlocking) return;
    SBLockScreenManager *manager = [%c(SBLockScreenManager) sharedInstance];
    if (manager && manager.lockScreenViewController) {
        [manager.lockScreenViewController activateCamera];
    }
}
- (void)swipeCamera:(UISwipeGestureRecognizer *)g {
    if (gPasscodeVisible || gUnlocking) return;
    SBLockScreenManager *manager = [%c(SBLockScreenManager) sharedInstance];
    if (manager && manager.lockScreenViewController) {
        UIView *v = manager.lockScreenViewController.view;
        [UIView animateWithDuration:0.18 animations:^{
            v.transform = CGAffineTransformMakeTranslation(0.0, -40.0);
        } completion:^(BOOL finished) {
            [manager.lockScreenViewController activateCamera];
            [UIView animateWithDuration:0.2 animations:^{
                v.transform = CGAffineTransformIdentity;
            }];
        }];
    }
}
- (void)swipeToday:(UISwipeGestureRecognizer *)g {
    if (gPasscodeVisible || gUnlocking) return;
    SBLockScreenManager *manager = [%c(SBLockScreenManager) sharedInstance];
    if (manager) {
        if ([manager respondsToSelector:@selector(presentTodayViewAnimated:)]) {
            [manager presentTodayViewAnimated:YES];
        }
    }
}
@end

@implementation LSTimerTarget
- (void)tick {
    LSUpdateCharge();
}
@end

%hook SBFLockScreenDateView

- (void)layoutSubviews {
    %orig;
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
        y = CGRectGetMaxY(timeLabel.frame) + 6.0;
    } else if (dateLabel) {
        y = CGRectGetMaxY(dateLabel.frame) + 4.0;
    }
    chargeLabel.frame = CGRectMake(0.0, y, w, 18.0);
    chargeLabel.hidden = gPasscodeVisible || gUnlocking;
    LSUpdateCharge();
    UIView *container = LSScreenContainer(self);
    LSEnsureOverlays(container);
}

%end

%hook _UIGlintyStringView

- (void)layoutSubviews {
    %orig;
    self.hidden = YES;
    self.alpha = 0.0;
    UIView *sliderContainer = self.superview;
    if (sliderContainer && sliderContainer != self.window) {
        sliderContainer.hidden = YES;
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
                if (!manager.isUILocked) {
                    LSSetLockOverlayHidden(YES);
                } else {
                    LSSetLockOverlayHidden(NO);
                }
                [UIView animateWithDuration:0.15 animations:^{
                    view.transform = CGAffineTransformIdentity;
                    view.alpha = 1.0;
                } completion:^(BOOL done) {
                    gUnlocking = NO;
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
    LSSetLockOverlayHidden(YES);
}

- (void)lockScreenViewControllerWillPresent:(id)arg1 {
    %orig;
    gUnlocking = NO;
    gPasscodeVisible = NO;
    LSSetLockOverlayHidden(NO);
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
