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

@interface LSCameraTarget : NSObject
- (void)tap;
- (void)swipeRight:(UISwipeGestureRecognizer *)g;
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
static UISwipeGestureRecognizer *gSwipeRecognizer = nil;
static BOOL gChargingTimerStarted = NO;
static BOOL gUnlocking = NO;

static void LSUpdateCharge(void);
static void LSEnsureOverlays(UIView *container);
static void LSSetLockOverlayHidden(BOOL hidden);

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
    [[UIColor whiteColor] setStroke];
    CGContextSetLineWidth(ctx, 1.2);
    UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(1.5, 3.5, 15.0, 9.0) cornerRadius:2.0];
    [body setLineWidth:1.2];
    [body stroke];
    UIBezierPath *top = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(6.0, 1.5, 6.0, 2.5) cornerRadius:1.0];
    [top setLineWidth:1.2];
    [top stroke];
    UIBezierPath *lens = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(7.0, 5.2, 4.5, 4.5)];
    [lens setLineWidth:1.2];
    [lens stroke];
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
    if (!topLockIconView) {
        topLockIconView = [[UIImageView alloc] initWithImage:LSLockIconImage()];
        topLockIconView.contentMode = UIViewContentModeScaleAspectFit;
        topLockIconView.alpha = 0.9;
    }
    if (topLockIconView.superview != container) {
        [container addSubview:topLockIconView];
    }
    topLockIconView.frame = CGRectMake(cx - 6.0, 14.0, 12.0, 15.0);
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
    }
    if (chargeLabel.superview != container) {
        [container addSubview:chargeLabel];
    }
    chargeLabel.frame = CGRectMake(0.0, 210.0, w, 18.0);
    LSUpdateCharge();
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
    if (!gSwipeRecognizer) {
        if (!gCameraTarget) {
            gCameraTarget = [[LSCameraTarget alloc] init];
        }
        gSwipeRecognizer = [[UISwipeGestureRecognizer alloc] initWithTarget:gCameraTarget action:@selector(swipeRight:)];
        gSwipeRecognizer.direction = UISwipeGestureRecognizerDirectionRight;
    }
    if (gSwipeRecognizer.view != container) {
        [container addGestureRecognizer:gSwipeRecognizer];
    }
}

@implementation LSCameraTarget
- (void)tap {
    SBLockScreenManager *manager = [%c(SBLockScreenManager) sharedInstance];
    if (manager && manager.lockScreenViewController) {
        [manager.lockScreenViewController activateCamera];
    }
}
- (void)swipeRight:(UISwipeGestureRecognizer *)g {
    [self tap];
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

%hook SpringBoard

- (void)_menuButtonDown:(id)arg1 {
    SBLockScreenManager *manager = [%c(SBLockScreenManager) sharedInstance];
    SBBacklightController *backlight = [%c(SBBacklightController) sharedInstance];
    BOOL screenOn = backlight ? backlight.screenIsOn : YES;
    if (screenOn && manager && manager.isUILocked && !gUnlocking) {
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
    LSSetLockOverlayHidden(YES);
}

- (void)lockScreenViewControllerWillPresent:(id)arg1 {
    %orig;
    gUnlocking = NO;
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
