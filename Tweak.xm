#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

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
@property (nonatomic, readonly) BOOL isUILocked;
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
static UIImage *gLockedImage = nil;
static UIImage *gUnlockedImage = nil;
static __weak UIView *gDateView = nil;
static __weak SBLockScreenViewController *gLockVC = nil;
static BOOL gUnlocking = NO;
static BOOL gPasscodeVisible = NO;
static BOOL gCameraVisible = NO;
static BOOL gBootEnsureQueued = NO;

static void LSEnsureOverlays(UIView *container);
static void LSSetOverlaysHidden(BOOL hidden);
static void LSSetPasscodeVisible(BOOL visible);
static void LSHideLockScreenSystemUI(BOOL hide);
static BOOL LSIsLockedNow(void);
static void LSRepositionBattery(UIView *root, UIView *dateView);
static void LSDisableSliderContainer(UIView *sliderView);
static void LSQueueBootEnsure(void);
static void LSStartPressHomePulse(void);
static void LSSetLockIconUnlocked(BOOL unlocked);

static id LSSafeValue(id obj, NSString *key) {
    if (!obj || !key.length) return nil;
    @try {
        return [obj valueForKey:key];
    } @catch (NSException *e) {
        return nil;
    }
}

static BOOL LSContains(NSString *s, NSString *needle) {
    if (![s isKindOfClass:[NSString class]] || ![needle isKindOfClass:[NSString class]]) return NO;
    return [s rangeOfString:needle options:NSCaseInsensitiveSearch].location != NSNotFound;
}

static NSString *LSLabelText(UILabel *label) {
    if (!label) return nil;
    if (label.text.length) return label.text;
    if (label.attributedText.length) return label.attributedText.string;
    if (label.accessibilityLabel.length) return label.accessibilityLabel;
    return nil;
}

static UIImage *LSLockIconImage(BOOL unlocked) {
    CGSize size = CGSizeMake(12.0, 15.0);
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx) {
        [[UIColor whiteColor] setStroke];
        CGContextSetLineWidth(ctx, 1.25);
        UIBezierPath *shackle = [UIBezierPath bezierPath];
        if (unlocked) {
            [shackle moveToPoint:CGPointMake(3.2, 6.8)];
            [shackle addLineToPoint:CGPointMake(3.2, 4.2)];
            [shackle addArcWithCenter:CGPointMake(6.0, 4.2) radius:2.8 startAngle:M_PI endAngle:0.0 clockwise:YES];
            [shackle addLineToPoint:CGPointMake(8.8, 2.8)];
        } else {
            [shackle moveToPoint:CGPointMake(3.0, 6.8)];
            [shackle addLineToPoint:CGPointMake(3.0, 4.2)];
            [shackle addArcWithCenter:CGPointMake(6.0, 4.2) radius:3.0 startAngle:M_PI endAngle:0.0 clockwise:YES];
            [shackle addLineToPoint:CGPointMake(9.0, 6.8)];
        }
        [shackle setLineWidth:1.25];
        [shackle stroke];
        UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(1.5, 6.5, 9.0, 7.0) cornerRadius:1.8];
        [[UIColor whiteColor] setFill];
        [body fill];
    }
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

static void LSSetLockIconUnlocked(BOOL unlocked) {
    if (!topLockIconView) return;
    if (!gLockedImage) gLockedImage = LSLockIconImage(NO);
    if (!gUnlockedImage) gUnlockedImage = LSLockIconImage(YES);
    topLockIconView.image = unlocked ? gUnlockedImage : gLockedImage;
}

static UIView *LSScreenContainer(UIView *fallback) {
    UIWindow *window = fallback.window;
    if (!window) {
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (w.isKeyWindow) {
                window = w;
                break;
            }
        }
    }
    return window ?: fallback;
}

static SBLockScreenManager *LSManager(void) {
    Class cls = NSClassFromString(@"SBLockScreenManager");
    if (!cls) return nil;
    return [cls sharedInstance];
}

static BOOL LSIsLockedNow(void) {
    SBLockScreenManager *m = LSManager();
    return m ? m.isUILocked : NO;
}

static void LSHideLockScreenSystemUI(BOOL hide) {
    UIView *view = gLockVC ? gLockVC.view : nil;
    if (view) {
        view.hidden = hide;
        view.alpha = hide ? 0.0 : 1.0;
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

static BOOL LSIsDescendant(UIView *view, UIView *ancestor) {
    if (!view || !ancestor) return NO;
    UIView *cur = view;
    while (cur) {
        if (cur == ancestor) return YES;
        cur = cur.superview;
    }
    return NO;
}

static BOOL LSLooksLikeBattery(UILabel *label) {
    NSString *text = LSLabelText(label);
    if (!text.length) return NO;
    return LSContains(text, @"заряд") ||
           LSContains(text, @"battery") ||
           LSContains(text, @"charge");
}

static void LSCollectBattery(UIView *view, UIView *dateRef, UILabel **best, NSInteger *score) {
    if (!view || !best || !score) return;
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *label = (UILabel *)view;
        if (label != pressHomeLabel) {
            NSString *text = LSLabelText(label);
            BOOL hasWord = LSLooksLikeBattery(label);
            BOOL hasPercent = LSContains(text, @"%");
            if (hasWord || hasPercent) {
                NSInteger s = 0;
                if (hasWord) s += 100;
                if (hasPercent) s += 30;
                if (dateRef && LSIsDescendant(label, dateRef)) s += 15;
                if (text.length > 80) s -= 20;
                if (s > *score) {
                    *score = s;
                    *best = label;
                }
            }
        }
    }
    for (UIView *sub in [view.subviews copy]) {
        LSCollectBattery(sub, dateRef, best, score);
    }
}

static UILabel *LSFindBatteryLabel(UIView *root, UIView *dateRef) {
    UILabel *best = nil;
    NSInteger score = 0;
    LSCollectBattery(root, dateRef, &best, &score);
    return best;
}

static UIView *LSFindDateReference(UIView *dateView) {
    if (!dateView) return nil;
    id obj = LSSafeValue(dateView, @"_dateLabel");
    if ([obj isKindOfClass:[UIView class]]) return (UIView *)obj;
    id timeObj = LSSafeValue(dateView, @"_timeLabel");
    if ([timeObj isKindOfClass:[UIView class]]) return (UIView *)timeObj;
    return nil;
}

static void LSAlignCenterY(UIView *moving, UIView *dateRef) {
    if (!moving || !moving.superview || !dateRef) return;
    moving.transform = CGAffineTransformIdentity;
    UIView *coord = moving.window ?: dateRef.window;
    if (!coord) coord = gLockVC.view ?: dateRef.superview;
    if (!coord) return;
    CGRect r = [dateRef convertRect:dateRef.bounds toView:coord];
    if (CGRectIsNull(r) || CGRectIsEmpty(r)) return;
    CGPoint p = CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r));
    CGPoint p2 = [coord convertPoint:p toView:moving.superview];
    CGRect f = moving.frame;
    f.origin.y = p2.y - f.size.height * 0.5;
    moving.frame = f;
}

static void LSRepositionBattery(UIView *root, UIView *dateView) {
    if (!dateView) dateView = gDateView;
    if (!dateView) return;
    UIView *dateRef = LSFindDateReference(dateView);
    if (!dateRef) return;
    if (!gLockVC) {
        SBLockScreenManager *m = LSManager();
        if (m) gLockVC = m.lockScreenViewController;
    }
    UIView *lockRoot = gLockVC ? gLockVC.view : root;
    if (!lockRoot) return;
    UILabel *battery = LSFindBatteryLabel(lockRoot, dateRef);
    if (!battery) {
        UIWindow *win = lockRoot.window ?: dateView.window;
        if (win && win != lockRoot) battery = LSFindBatteryLabel(win, dateRef);
    }
    if (battery) {
        LSAlignCenterY(battery, dateRef);
        battery.hidden = gPasscodeVisible || gCameraVisible || gUnlocking;
    }
}

static void LSDisableSliderContainer(UIView *sliderView) {
    if (!sliderView) return;
    UIView *container = sliderView.superview;
    if (!container) return;
    if ([container isKindOfClass:[UIWindow class]]) return;
    if (gLockVC && container == gLockVC.view) return;
    NSString *name = NSStringFromClass([container class]);
    if (LSContains(name, @"SBLockScreenView")) return;
    if (!LSContains(name, @"Slider") && !LSContains(name, @"Scroll") && !LSContains(name, @"Glinty")) return;
    container.hidden = YES;
    container.alpha = 0.0;
    container.userInteractionEnabled = NO;
    for (UIGestureRecognizer *g in container.gestureRecognizers) {
        if ([g isKindOfClass:[UIPanGestureRecognizer class]]) g.enabled = NO;
    }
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

static void LSStartPressHomePulse(void) {
    if (!pressHomeLabel) return;
    CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"opacity"];
    anim.fromValue = @0.95;
    anim.toValue = @0.65;
    anim.duration = 0.9;
    anim.autoreverses = YES;
    anim.repeatCount = HUGE_VALF;
    anim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [pressHomeLabel.layer addAnimation:anim forKey:@"ls_pulse"];
}

static void LSEnsureOverlays(UIView *container) {
    if (!container) return;
    if (!LSIsLockedNow() || gUnlocking || gCameraVisible || gPasscodeVisible) {
        LSSetOverlaysHidden(YES);
        if (!LSIsLockedNow() || gUnlocking) {
            LSHideLockScreenSystemUI(YES);
        }
        return;
    }
    CGFloat w = CGRectGetWidth(container.bounds);
    CGFloat h = CGRectGetHeight(container.bounds);
    CGFloat cx = CGRectGetMidX(container.bounds);
    if (!gLockedImage) gLockedImage = LSLockIconImage(NO);
    if (!gUnlockedImage) gUnlockedImage = LSLockIconImage(YES);
    if (!topLockIconView) {
        topLockIconView = [[UIImageView alloc] initWithImage:gLockedImage];
        topLockIconView.contentMode = UIViewContentModeScaleAspectFit;
        topLockIconView.alpha = 0.95;
        [container addSubview:topLockIconView];
    }
    LSSetLockIconUnlocked(NO);
    if (topLockIconView.superview != container) [container addSubview:topLockIconView];
    topLockIconView.frame = CGRectMake(cx - 6.0, 2.0, 12.0, 15.0);
    topLockIconView.hidden = NO;
    if (!customPageControl) {
        customPageControl = [[UIPageControl alloc] initWithFrame:CGRectZero];
        customPageControl.numberOfPages = 2;
        customPageControl.currentPage = 1;
        customPageControl.pageIndicatorTintColor = [[UIColor whiteColor] colorWithAlphaComponent:0.35];
        customPageControl.currentPageIndicatorTintColor = [UIColor whiteColor];
        customPageControl.userInteractionEnabled = NO;
    }
    customPageControl.currentPage = 1;
    if (customPageControl.superview != container) [container addSubview:customPageControl];
    customPageControl.frame = CGRectMake(cx - 17.0, h - 24.0, 34.0, 20.0);
    customPageControl.hidden = NO;
    if (!pressHomeLabel) {
        pressHomeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        pressHomeLabel.text = @"Нажмите кнопку «Домой»,\nчтобы разблокировать";
        pressHomeLabel.textColor = [[UIColor whiteColor] colorWithAlphaComponent:0.85];
        pressHomeLabel.textAlignment = NSTextAlignmentCenter;
        if ([UIFont respondsToSelector:@selector(systemFontOfSize:weight:)]) {
            pressHomeLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
        } else {
            pressHomeLabel.font = [UIFont boldSystemFontOfSize:13.5];
        }
        pressHomeLabel.numberOfLines = 2;
        pressHomeLabel.adjustsFontSizeToFitWidth = YES;
        pressHomeLabel.minimumScaleFactor = 0.7;
        [container addSubview:pressHomeLabel];
        LSStartPressHomePulse();
    }
    if (pressHomeLabel.superview != container) [container addSubview:pressHomeLabel];
    pressHomeLabel.frame = CGRectMake(8.0, h - 65.0, w - 16.0, 36.0);
    pressHomeLabel.hidden = NO;
}

static void LSQueueBootEnsure(void) {
    if (gBootEnsureQueued) return;
    gBootEnsureQueued = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        gBootEnsureQueued = NO;
        SBLockScreenManager *m = LSManager();
        if (!m || !m.isUILocked) return;
        SBLockScreenViewController *vc = m.lockScreenViewController;
        if (!vc) return;
        gLockVC = vc;
        UIView *container = LSScreenContainer(vc.view);
        if (!container) return;
        LSEnsureOverlays(container);
        LSSetOverlaysHidden(NO);
        LSRepositionBattery(vc.view, gDateView);
    });
}

%group LS18GlintyHooks
%hook _UIGlintyStringView
- (void)layoutSubviews {
    %orig;
    self.hidden = YES;
    self.alpha = 0.0;
    self.userInteractionEnabled = NO;
    LSDisableSliderContainer(self);
    if (!gCameraVisible && !gPasscodeVisible) {
        UIView *container = LSScreenContainer(self);
        LSEnsureOverlays(container);
    }
}
- (void)didMoveToWindow {
    %orig;
    self.hidden = YES;
    self.alpha = 0.0;
    self.userInteractionEnabled = NO;
    LSDisableSliderContainer(self);
    if (!gCameraVisible && !gPasscodeVisible) {
        UIView *container = LSScreenContainer(self);
        LSEnsureOverlays(container);
    }
}
%end
%end

%group LS18SliderHooks
%hook SBLockScreenSliderView
- (void)layoutSubviews {
    %orig;
    self.hidden = YES;
    self.alpha = 0.0;
    self.userInteractionEnabled = NO;
    LSDisableSliderContainer(self);
}
- (void)didMoveToWindow {
    %orig;
    self.hidden = YES;
    self.alpha = 0.0;
    self.userInteractionEnabled = NO;
    LSDisableSliderContainer(self);
}
%end
%end

%group LS18DateAndLockScreenHooks

%hook SBFLockScreenDateView
- (void)layoutSubviews {
    %orig;
    gDateView = self;
    self.clipsToBounds = NO;
    if (!LSIsLockedNow() || gUnlocking || gCameraVisible || gPasscodeVisible) {
        LSSetOverlaysHidden(YES);
        return;
    }
    UIView *container = LSScreenContainer(self);
    LSEnsureOverlays(container);
    UIView *root = gLockVC ? gLockVC.view : container;
    LSRepositionBattery(root, self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        LSRepositionBattery(root, gDateView);
    });
}
- (void)didMoveToWindow {
    %orig;
    gDateView = self;
    if (LSIsLockedNow() && !gCameraVisible && !gPasscodeVisible) {
        UIView *container = LSScreenContainer(self);
        LSEnsureOverlays(container);
        LSSetOverlaysHidden(NO);
        LSRepositionBattery(container, self);
    }
}
%end

%hook SBLockScreenView
- (void)layoutSubviews {
    %orig;
    if (gCameraVisible || gPasscodeVisible) {
        LSSetOverlaysHidden(YES);
        return;
    }
    UIView *container = LSScreenContainer(self);
    LSEnsureOverlays(container);
    UIView *root = gLockVC ? gLockVC.view : self;
    LSRepositionBattery(root, gDateView);
}
%end

%hook SBLockScreenViewController
- (void)viewDidLayoutSubviews {
    %orig;
    gLockVC = (SBLockScreenViewController *)self;
    if (gCameraVisible || gPasscodeVisible) {
        LSSetOverlaysHidden(YES);
        return;
    }
    UIView *container = LSScreenContainer(self.view);
    LSEnsureOverlays(container);
    LSRepositionBattery(self.view, gDateView);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        LSRepositionBattery(self.view, gDateView);
    });
}
- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    gLockVC = (SBLockScreenViewController *)self;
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
    gLockVC = (SBLockScreenViewController *)self;
    if (LSIsLockedNow() && !gCameraVisible && !gPasscodeVisible) {
        LSHideLockScreenSystemUI(NO);
        UIView *container = LSScreenContainer(self.view);
        LSEnsureOverlays(container);
        LSSetOverlaysHidden(NO);
        LSRepositionBattery(self.view, gDateView);
        LSQueueBootEnsure();
    }
}
- (void)activateCamera {
    gCameraVisible = YES;
    LSSetOverlaysHidden(YES);
    %orig;
}
%end
%end

%group LS18CameraHooks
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
%end

%group LS18PasscodeViewHooks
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
    if (newWindow == nil) LSSetPasscodeVisible(NO);
}
%end
%end

%group LS18KeypadPasscodeHooks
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
    if (newWindow == nil) LSSetPasscodeVisible(NO);
}
%end
%end

%group LS18SpringBoardHooks
%hook SpringBoard
- (void)_menuButtonDown:(id)arg1 {
    SBLockScreenManager *manager = LSManager();
    SBBacklightController *backlight = [%c(SBBacklightController) sharedInstance];
    BOOL screenOn = backlight ? backlight.screenIsOn : YES;
    if (!screenOn) {
        %orig;
        return;
    }
    if (!manager) {
        %orig;
        return;
    }
    if (gCameraVisible || gPasscodeVisible) {
        %orig;
        return;
    }
    if (!gLockVC) gLockVC = manager.lockScreenViewController;
    if (manager.lockScreenViewController) {
        UIView *container = LSScreenContainer(manager.lockScreenViewController.view);
        LSEnsureOverlays(container);
        LSSetOverlaysHidden(NO);
        LSRepositionBattery(manager.lockScreenViewController.view, gDateView);
    }
    if (!gPasscodeVisible && !gCameraVisible && manager.isUILocked && !gUnlocking) {
        gUnlocking = YES;
        LSSetLockIconUnlocked(YES);
        UIView *view = manager.lockScreenViewController ? manager.lockScreenViewController.view : nil;
        if (view) {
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
                        } else {
                            LSSetLockIconUnlocked(NO);
                        }
                    }];
                });
            }];
        } else {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [manager unlockUIFromSource:0 withOptions:nil];
                gUnlocking = NO;
            });
        }
    }
    %orig;
}
- (void)lockScreenViewControllerDidDismiss:(id)arg1 {
    %orig;
    gUnlocking = NO;
    gPasscodeVisible = NO;
    gCameraVisible = NO;
    LSSetLockIconUnlocked(NO);
    LSSetOverlaysHidden(YES);
    LSHideLockScreenSystemUI(YES);
}
- (void)lockScreenViewControllerWillPresent:(id)arg1 {
    %orig;
    gUnlocking = NO;
    gPasscodeVisible = NO;
    gCameraVisible = NO;
    LSHideLockScreenSystemUI(NO);
    if (!gLockVC) {
        SBLockScreenManager *m = LSManager();
        if (m) gLockVC = m.lockScreenViewController;
    }
    UIView *container = nil;
    for (UIWindow *w in [UIApplication sharedApplication].windows) {
        if (w.isKeyWindow) {
            container = w;
            break;
        }
    }
    LSEnsureOverlays(container);
    LSSetLockIconUnlocked(NO);
    LSSetOverlaysHidden(NO);
    LSQueueBootEnsure();
}
- (void)applicationDidBecomeActive:(id)arg1 {
    %orig;
    LSQueueBootEnsure();
}
- (void)_handleLockStateChanged {
    %orig;
    LSQueueBootEnsure();
}
%end
%end

%ctor {
    @autoreleasepool {
        %init(LS18DateAndLockScreenHooks);
        %init(LS18SpringBoardHooks);
        if (NSClassFromString(@"_UIGlintyStringView")) %init(LS18GlintyHooks);
        if (NSClassFromString(@"SBLockScreenSliderView")) %init(LS18SliderHooks);
        if (NSClassFromString(@"SBLockScreenCameraController")) %init(LS18CameraHooks);
        if (NSClassFromString(@"SBLockScreenPasscodeView")) %init(LS18PasscodeViewHooks);
        if (NSClassFromString(@"SBUIPasscodeLockViewWithKeypad")) %init(LS18KeypadPasscodeHooks);
        [[NSNotificationCenter defaultCenter] addObserverForName:@"com.apple.springboard.lockcomplete"
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            LSQueueBootEnsure();
        }];
        [[NSNotificationCenter defaultCenter] addObserverForName:@"com.apple.springboard.lockstate"
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            LSQueueBootEnsure();
        }];
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            LSQueueBootEnsure();
        }];
    }
}
