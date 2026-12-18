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

static UIPageControl *customPageControl = nil;
static UIImageView *topLockIconView = nil;
static UILabel *pressHomeLabel = nil;
static UILabel *chargeLabel = nil;
static BOOL gSlideHidden = NO;

static void LSUpdateCharge(void);
static void LSStartChargeTimer(void);

static UIImage *LSLockIconImage(void) {
    CGSize size = CGSizeMake(24.0, 28.0);
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    [[UIColor whiteColor] setStroke];
    CGContextSetLineWidth(ctx, 1.8);
    UIBezierPath *shackle = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(6.0, 2.0, 12.0, 12.0) cornerRadius:6.0];
    [shackle setLineWidth:1.8];
    [shackle stroke];
    UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3.0, 12.0, 18.0, 14.0) cornerRadius:3.0];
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

static void LSUpdateCharge(void) {
    UIDevice *dev = [UIDevice currentDevice];
    dev.batteryMonitoringEnabled = YES;
    float level = dev.batteryLevel * 100.0f;
    if (level < 0) level = 0;
    if (chargeLabel) {
        chargeLabel.text = [NSString stringWithFormat:@"Заряд: %.0f%%", level];
    }
}

@interface LSTimerTarget : NSObject
- (void)tick;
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
    UILabel *timeLabel = nil;
    for (UIView *sub in self.subviews) {
        if ([sub isKindOfClass:[UILabel class]]) {
            UILabel *label = (UILabel *)sub;
            if (label != dateLabel && label.font.pointSize > 40.0) {
                timeLabel = label;
            }
        }
    }
    if (!timeLabel) {
        timeLabel = [self valueForKey:@"_timeLabel"];
    }
    CGFloat w = CGRectGetWidth(self.bounds);
    if (timeLabel) {
        if ([UIFont respondsToSelector:@selector(systemFontOfSize:weight:)]) {
            timeLabel.font = [UIFont systemFontOfSize:96.0 weight:UIFontWeightBold];
        } else {
            timeLabel.font = [UIFont boldSystemFontOfSize:96.0];
        }
        timeLabel.textAlignment = NSTextAlignmentCenter;
        timeLabel.frame = CGRectMake(0.0, 88.0, w, 104.0);
    }
    if (dateLabel) {
        dateLabel.textAlignment = NSTextAlignmentCenter;
        if ([UIFont respondsToSelector:@selector(systemFontOfSize:weight:)]) {
            dateLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
        } else {
            dateLabel.font = [UIFont boldSystemFontOfSize:17.0];
        }
        dateLabel.frame = CGRectMake(0.0, 56.0, w, 24.0);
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
        LSStartChargeTimer();
    }
    chargeLabel.frame = CGRectMake(0.0, 198.0, w, 18.0);
    UIView *container = LSScreenContainer(self);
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
    topLockIconView.frame = CGRectMake(cx - 12.0, 18.0, 24.0, 28.0);
    if (!customPageControl) {
        customPageControl = [[UIPageControl alloc] initWithFrame:CGRectZero];
        customPageControl.numberOfPages = 3;
        customPageControl.currentPage = 1;
        customPageControl.pageIndicatorTintColor = [[UIColor whiteColor] colorWithAlphaComponent:0.35];
        customPageControl.currentPageIndicatorTintColor = [UIColor whiteColor];
        customPageControl.userInteractionEnabled = NO;
        [container addSubview:customPageControl];
    }
    if (customPageControl.superview != container) {
        [container addSubview:customPageControl];
    }
    CGFloat cw = CGRectGetWidth(container.bounds);
    CGFloat ch = CGRectGetHeight(container.bounds);
    customPageControl.frame = CGRectMake(0.0, ch - 90.0, cw, 20.0);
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
    if (!pressHomeLabel) {
        pressHomeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        pressHomeLabel.text = @"Нажмите кнопку «Домой», чтобы разблокировать";
        pressHomeLabel.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.85];
        pressHomeLabel.textAlignment = NSTextAlignmentCenter;
        if ([UIFont respondsToSelector:@selector(systemFontOfSize:weight:)]) {
            pressHomeLabel.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightMedium];
        } else {
            pressHomeLabel.font = [UIFont boldSystemFontOfSize:16.0];
        }
        pressHomeLabel.numberOfLines = 2;
        pressHomeLabel.adjustsFontSizeToFitWidth = YES;
        pressHomeLabel.minimumScaleFactor = 0.7;
        [container addSubview:pressHomeLabel];
    }
    if (pressHomeLabel.superview != container) {
        [container addSubview:pressHomeLabel];
    }
    CGFloat w = CGRectGetWidth(container.bounds);
    CGFloat h = CGRectGetHeight(container.bounds);
    pressHomeLabel.frame = CGRectMake(8.0, h - 58.0, w - 16.0, 44.0);
    if (!gSlideHidden) {
        gSlideHidden = YES;
        LSStartChargeTimer();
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
            [UIView animateWithDuration:0.15 animations:^{
                view.transform = CGAffineTransformIdentity;
                view.alpha = 1.0;
            }];
        }];
    }
    %orig;
}

%end
