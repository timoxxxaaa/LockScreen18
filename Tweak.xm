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
static BOOL gSlideHidden = NO;

static void LSUpdateCharge(void);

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
    CGSize size = CGSizeMake(22.0, 16.0);
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    [[UIColor whiteColor] setStroke];
    CGContextSetLineWidth(ctx, 1.4);
    UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(2.0, 4.0, 18.0, 11.0) cornerRadius:2.2];
    [body setLineWidth:1.4];
    [body stroke];
    UIBezierPath *top = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(7.5, 1.8, 7.0, 3.0) cornerRadius:1.2];
    [top setLineWidth:1.4];
    [top stroke];
    UIBezierPath *lens = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(8.5, 6.2, 5.5, 5.5)];
    [lens setLineWidth:1.4];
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

static void LSSetLockOverlayHidden(BOOL hidden) {
    if (pressHomeLabel) pressHomeLabel.hidden = hidden;
    if (customPageControl) customPageControl.hidden = hidden;
    if (topLockIconView) topLockIconView.hidden = hidden;
    if (cameraButton) cameraButton.hidden = hidden;
    if (chargeLabel) chargeLabel.hidden = hidden;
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

static void LSStartChargeTimer(void) {
    static NSTimer *t = nil;
    if (t) return;
    LSTimerTarget *target = [[LSTimerTarget alloc] init];
    t = [NSTimer scheduledTimerWithTimeInterval:1.0
                                         target:target
                                       selector:@selector(tick)
                                       userInfo:nil
                                        repeats:YES];
    LSUpdateCharge();
}

%hook SBFLockScreenDateView

- (void)layoutSubviews {
    %orig;
    UILabel *dateLabel = [self valueForKey:@"_dateLabel"];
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
        LSStartChargeTimer();
    }
    if (chargeLabel.superview != self) {
        [self addSubview:chargeLabel];
    }
    if (dateLabel) {
        CGRect df = dateLabel.frame;
        chargeLabel.frame = CGRectMake(0.0, df.origin.y, CGRectGetWidth(self.bounds), df.size.height);
    } else {
        chargeLabel.frame = CGRectMake(0.0, 175.0, CGRectGetWidth(self.bounds), 18.0);
    }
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
    CGFloat w = CGRectGetWidth(container.bounds);
    CGFloat h = CGRectGetHeight(container.bounds);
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
        [container addSubview:pressHomeLabel];
    }
    if (pressHomeLabel.superview != container) {
        [container addSubview:pressHomeLabel];
    }
    pressHomeLabel.frame = CGRectMake(8.0, h - 68.0, w - 16.0, 40.0);
    if (!topLockIconView) {
        topLockIconView = [[UIImageView alloc] initWithImage:LSLockIconImage()];
        topLockIconView.contentMode = UIViewContentModeScaleAspectFit;
        topLockIconView.alpha = 0.9;
        [container addSubview:topLockIconView];
    }
    if (topLockIconView.superview != container) {
        [container addSubview:topLockIconView];
    }
    CGFloat cx = CGRectGetMidX(container.bounds);
    topLockIconView.frame = CGRectMake(cx - 6.0, 14.0, 12.0, 15.0);
    if (!customPageControl) {
        customPageControl = [[UIPageControl alloc] initWithFrame:CGRectZero];
        customPageControl.numberOfPages = 2;
        customPageControl.currentPage = 0;
        customPageControl.pageIndicatorTintColor = [[UIColor whiteColor] colorWithAlphaComponent:0.35];
        customPageControl.currentPageIndicatorTintColor = [UIColor whiteColor];
        customPageControl.userInteractionEnabled = NO;
        [container addSubview:customPageControl];
    }
    if (customPageControl.superview != container) {
        [container addSubview:customPageControl];
    }
    CGFloat dotsW = 36.0;
    customPageControl.frame = CGRectMake(cx - dotsW - 20.0, h - 92.0, dotsW, 20.0);
    if (!cameraButton) {
        cameraButton = [UIButton buttonWithType:UIButtonTypeCustom];
        [cameraButton setImage:LSCameraIconImage() forState:UIControlStateNormal];
        cameraButton.alpha = 0.9;
        if (!gCameraTarget) {
            gCameraTarget = [[LSCameraTarget alloc] init];
        }
        [cameraButton addTarget:gCameraTarget action:@selector(tap) forControlEvents:UIControlEventTouchUpInside];
        UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:gCameraTarget action:@selector(swipeRight:)];
        swipe.direction = UISwipeGestureRecognizerDirectionRight;
        [cameraButton addGestureRecognizer:swipe];
        [container addSubview:cameraButton];
    }
    if (cameraButton.superview != container) {
        [container addSubview:cameraButton];
    }
    cameraButton.frame = CGRectMake(cx + 14.0, h - 96.0, 32.0, 28.0);
    if (!gSlideHidden) {
        gSlideHidden = YES;
    }
}

%end

%hook SBLockScreenView

- (void)layoutSubviews {
    %orig;
    UIView *container = LSScreenContainer(self);
    if (pressHomeLabel && pressHomeLabel.superview != container) {
        [container addSubview:pressHomeLabel];
    }
    if (customPageControl && customPageControl.superview != container) {
        [container addSubview:customPageControl];
    }
    if (topLockIconView && topLockIconView.superview != container) {
        [container addSubview:topLockIconView];
    }
    if (cameraButton && cameraButton.superview != container) {
        [container addSubview:cameraButton];
    }
}

%end

%hook SpringBoard

- (void)_menuButtonDown:(id)arg1 {
    SBLockScreenManager *manager = [%c(SBLockScreenManager) sharedInstance];
    if (manager && manager.isUILocked) {
        UIView *view = manager.lockScreenViewController.view;
        [UIView animateWithDuration:0.12 animations:^{
            view.transform = CGAffineTransformMakeScale(0.97, 0.97);
            view.alpha = 0.9;
        } completion:^(BOOL finished) {
            [manager unlockUIFromSource:0 withOptions:nil];
            LSSetLockOverlayHidden(YES);
            [UIView animateWithDuration:0.15 animations:^{
                view.transform = CGAffineTransformIdentity;
                view.alpha = 1.0;
            }];
        }];
    }
    %orig;
}

- (void)lockScreenViewControllerDidDismiss:(id)arg1 {
    %orig;
    LSSetLockOverlayHidden(YES);
}

- (void)lockScreenViewControllerWillPresent:(id)arg1 {
    %orig;
    LSSetLockOverlayHidden(NO);
}

%end
