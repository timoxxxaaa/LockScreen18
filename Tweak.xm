#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <math.h>
#include <stdint.h>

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
static __weak UIView *gDateView = nil;
static __weak UIViewController *gLockVC = nil;
static BOOL gUnlocking = NO;
static BOOL gPasscodeVisible = NO;
static BOOL gCameraVisible = NO;
static BOOL gLayoutRefreshQueued = NO;
static NSHashTable *gSliderViews = nil;

static const void *kLS18BlockedSliderViewKey = &kLS18BlockedSliderViewKey;
static const void *kLS18HitTestOriginalIMPKey = &kLS18HitTestOriginalIMPKey;
static const void *kLS18DelegateOriginalIMPKey = &kLS18DelegateOriginalIMPKey;

static void LSEnsureOverlays(UIView *container);
static void LSSetOverlaysHidden(BOOL hidden);
static void LSSetPasscodeVisible(BOOL visible);
static void LSHideLockScreenSystemUI(BOOL hide);
static BOOL LSIsLockedNow(void);
static void LSDisableNativeSlider(UIView *root);
static void LSRepositionBatteryInView(UIView *root, UIView *dateView);
static void LSRequestLayoutRefresh(void);

static id LSSafeValueForKey(id object, NSString *key) {
    if (!object || key.length == 0) return nil;
    @try {
        return [object valueForKey:key];
    } @catch (NSException *exception) {
        return nil;
    }
}

static BOOL LSStringContains(NSString *string, NSString *needle) {
    if (![string isKindOfClass:[NSString class]] || ![needle isKindOfClass:[NSString class]]) return NO;
    return [string rangeOfString:needle options:NSCaseInsensitiveSearch].location != NSNotFound;
}

static NSString *LSLabelText(UILabel *label) {
    if (!label) return nil;
    if (label.text.length > 0) return label.text;
    if (label.attributedText.length > 0) return label.attributedText.string;
    if (label.accessibilityLabel.length > 0) return label.accessibilityLabel;
    return nil;
}

static BOOL LSViewIsLockScreenView(UIView *view) {
    return view && [NSStringFromClass([view class]) isEqualToString:@"SBLockScreenView"];
}

static BOOL LSViewHasSliderInstruction(UIView *view);

static BOOL LSViewHasSliderClassName(UIView *view) {
    if (!view) return NO;
    NSString *name = NSStringFromClass([view class]);
    return LSStringContains(name, @"LockScreenSlider") ||
           LSStringContains(name, @"SlideToUnlock") ||
           LSStringContains(name, @"GlintyString") ||
           LSStringContains(name, @"SliderKnob") ||
           LSStringContains(name, @"SliderThumb") ||
           LSStringContains(name, @"SliderHandle");
}

static BOOL LSViewIsPreciseSliderGestureTarget(UIView *view) {
    if (!view) return NO;
    NSString *name = NSStringFromClass([view class]);
    return LSStringContains(name, @"GlintyString") ||
           LSStringContains(name, @"SliderKnob") ||
           LSStringContains(name, @"SliderThumb") ||
           LSStringContains(name, @"SliderHandle") ||
           LSViewHasSliderInstruction(view);
}

static BOOL LSViewHasSliderInstruction(UIView *view) {
    if (![view isKindOfClass:[UILabel class]]) return NO;
    NSString *text = LSLabelText((UILabel *)view);
    return LSStringContains(text, @"slide to unlock") ||
           LSStringContains(text, @"slide to") ||
           LSStringContains(text, @"сдвиньте для разблокировки") ||
           LSStringContains(text, @"передвиньте для разблокировки") ||
           LSStringContains(text, @"разблокируйте");
}

static BOOL LSViewIsBlockedSlider(UIView *view) {
    return view && [objc_getAssociatedObject(view, kLS18BlockedSliderViewKey) boolValue];
}

static BOOL LSViewIsInsideBlockedSlider(UIView *view) {
    UIView *current = view;
    while (current) {
        if (LSViewIsBlockedSlider(current)) return YES;
        current = current.superview;
    }
    return NO;
}

static UIView *LS18DynamicHitTest(id self, SEL selector, CGPoint point, UIEvent *event) {
    if (LSViewIsBlockedSlider((UIView *)self)) return nil;

    IMP original = NULL;
    Class currentClass = object_getClass(self);
    while (currentClass) {
        NSValue *storedValue = objc_getAssociatedObject((id)currentClass, kLS18HitTestOriginalIMPKey);
        if (storedValue) {
            original = (IMP)[storedValue pointerValue];
            break;
        }
        currentClass = class_getSuperclass(currentClass);
    }

    if (original && original != (IMP)LS18DynamicHitTest) {
        UIView *(*callOriginal)(id, SEL, CGPoint, UIEvent *) = (UIView *(*)(id, SEL, CGPoint, UIEvent *))original;
        return callOriginal(self, selector, point, event);
    }
    return nil;
}

static void LSInstallHitTestFilterForView(UIView *view) {
    if (!view) return;

    Class viewClass = object_getClass(view);
    SEL selector = @selector(hitTest:withEvent:);
    Method method = class_getInstanceMethod(viewClass, selector);
    if (!method || method_getImplementation(method) == (IMP)LS18DynamicHitTest) return;

    IMP original = method_getImplementation(method);
    const char *types = method_getTypeEncoding(method);

    if (class_addMethod(viewClass, selector, (IMP)LS18DynamicHitTest, types)) {
        objc_setAssociatedObject((id)viewClass, kLS18HitTestOriginalIMPKey,
                                 [NSValue valueWithPointer:original], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else {
        Method ownMethod = class_getInstanceMethod(viewClass, selector);
        if (!ownMethod || method_getImplementation(ownMethod) == (IMP)LS18DynamicHitTest) return;
        original = method_setImplementation(ownMethod, (IMP)LS18DynamicHitTest);
        objc_setAssociatedObject((id)viewClass, kLS18HitTestOriginalIMPKey,
                                 [NSValue valueWithPointer:original], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static UIImage *LSLockIconImage(void) {
    CGSize size = CGSizeMake(12.0, 15.0);
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx) {
        [[UIColor whiteColor] setStroke];
        CGContextSetLineWidth(ctx, 1.2);
        UIBezierPath *shackle = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3.0, 1.0, 6.0, 7.0) cornerRadius:3.0];
        shackle.lineWidth = 1.2;
        [shackle stroke];
        UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(1.0, 6.5, 10.0, 7.5) cornerRadius:1.8];
        [[UIColor whiteColor] setFill];
        [body fill];
    }
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

static UIView *LSScreenContainer(UIView *fallback) {
    UIWindow *window = fallback.window;
    if (!window) {
        for (UIWindow *candidate in [UIApplication sharedApplication].windows) {
            if (candidate.isKeyWindow) {
                window = candidate;
                break;
            }
        }
    }
    return window ?: fallback;
}

static BOOL LSIsLockedNow(void) {
    SBLockScreenManager *manager = [%c(SBLockScreenManager) sharedInstance];
    return manager ? manager.isUILocked : NO;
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

static BOOL LSViewIsDescendantOfView(UIView *view, UIView *ancestor) {
    if (!view || !ancestor) return NO;
    UIView *current = view;
    while (current) {
        if (current == ancestor) return YES;
        current = current.superview;
    }
    return NO;
}

static BOOL LSGestureTargetLooksLikeSlider(UIGestureRecognizer *gesture) {
    if (!gesture) return NO;
    id targets = LSSafeValueForKey(gesture, @"_targets");
    if (![targets isKindOfClass:[NSArray class]]) return NO;

    for (id targetEntry in (NSArray *)targets) {
        id target = LSSafeValueForKey(targetEntry, @"_target");
        id actionValue = LSSafeValueForKey(targetEntry, @"_action");
        NSString *targetName = target ? NSStringFromClass([target class]) : @"";
        NSString *actionName = @"";

        if ([actionValue isKindOfClass:[NSString class]]) {
            actionName = (NSString *)actionValue;
        } else if ([actionValue respondsToSelector:@selector(pointerValue)]) {
            SEL action = (SEL)(uintptr_t)[actionValue pointerValue];
            if (action) actionName = NSStringFromSelector(action);
        }

        if (LSStringContains(targetName, @"Slider") ||
            LSStringContains(targetName, @"Unlock") ||
            LSStringContains(targetName, @"Glinty") ||
            LSStringContains(actionName, @"slider") ||
            LSStringContains(actionName, @"unlock") ||
            LSStringContains(actionName, @"slidetounlock")) {
            return YES;
        }
    }
    return NO;
}

static BOOL LSPointIsInsideSliderView(CGPoint point, UIView *gestureView) {
    if (!gestureView || !gSliderViews) return NO;

    BOOL hasPreciseTarget = NO;
    for (UIView *sliderView in gSliderViews) {
        if (LSViewIsPreciseSliderGestureTarget(sliderView)) {
            hasPreciseTarget = YES;
            CGRect sliderRect = [sliderView convertRect:sliderView.bounds toView:gestureView];
            if (!CGRectIsNull(sliderRect) && !CGRectIsEmpty(sliderRect)) {
                sliderRect = CGRectInset(sliderRect, -8.0, -8.0);
                if (CGRectContainsPoint(sliderRect, point)) return YES;
            }
        }
    }

    if (hasPreciseTarget) return NO;

    for (UIView *sliderView in gSliderViews) {
        if (!sliderView || !sliderView.superview) continue;
        CGRect sliderRect = [sliderView convertRect:sliderView.bounds toView:gestureView];
        if (CGRectIsNull(sliderRect) || CGRectIsEmpty(sliderRect)) continue;
        CGFloat height = CGRectGetHeight(sliderRect);
        CGFloat parentHeight = CGRectGetHeight(gestureView.bounds);
        if (height <= 0.0 || parentHeight <= 0.0 || height > MIN(76.0, parentHeight * 0.18)) continue;
        sliderRect = CGRectInset(sliderRect, -6.0, -6.0);
        if (CGRectContainsPoint(sliderRect, point)) return YES;
    }
    return NO;
}

static BOOL LSShouldBlockSliderGesture(UIGestureRecognizer *gesture) {
    if (!gesture) return NO;

    if (LSViewIsInsideBlockedSlider(gesture.view)) return YES;
    if (LSGestureTargetLooksLikeSlider(gesture)) return YES;

    BOOL isPan = [gesture isKindOfClass:[UIPanGestureRecognizer class]];
    BOOL isTap = [gesture isKindOfClass:[UITapGestureRecognizer class]];
    if (!isPan && !isTap) return NO;

    UIView *gestureView = gesture.view;
    if (!gestureView) return NO;
    CGPoint point = [gesture locationInView:gestureView];
    if (!LSPointIsInsideSliderView(point, gestureView)) return NO;

    if (isTap) return YES;

    UIPanGestureRecognizer *pan = (UIPanGestureRecognizer *)gesture;
    CGPoint velocity = [pan velocityInView:gestureView];
    CGPoint translation = [pan translationInView:gestureView];
    BOOL horizontal = fabs(velocity.x) >= fabs(velocity.y) * 0.8 ||
                      fabs(translation.x) >= fabs(translation.y) * 0.8;
    BOOL movingRight = velocity.x > 0.0 || translation.x > 0.0;
    return horizontal && movingRight;
}

static BOOL LS18GestureDelegateShouldBegin(id self, SEL selector, UIGestureRecognizer *gesture) {
    if (LSShouldBlockSliderGesture(gesture)) return NO;

    Class currentClass = object_getClass(self);
    while (currentClass) {
        NSValue *storedValue = objc_getAssociatedObject((id)currentClass, kLS18DelegateOriginalIMPKey);
        if (storedValue) {
            IMP original = (IMP)[storedValue pointerValue];
            if (original) {
                BOOL (*callOriginal)(id, SEL, UIGestureRecognizer *) = (BOOL (*)(id, SEL, UIGestureRecognizer *))original;
                return callOriginal(self, selector, gesture);
            }
            return YES;
        }
        currentClass = class_getSuperclass(currentClass);
    }
    return YES;
}

static void LSInstallGestureDelegateFilter(UIGestureRecognizer *gesture) {
    id delegate = gesture.delegate;
    if (!delegate) return;

    Class delegateClass = object_getClass(delegate);
    SEL selector = @selector(gestureRecognizerShouldBegin:);
    Method method = class_getInstanceMethod(delegateClass, selector);

    if (method && method_getImplementation(method) == (IMP)LS18GestureDelegateShouldBegin) return;

    IMP original = method ? method_getImplementation(method) : NULL;
    const char *types = method ? method_getTypeEncoding(method) : "c@:@";

    if (class_addMethod(delegateClass, selector, (IMP)LS18GestureDelegateShouldBegin, types)) {
        objc_setAssociatedObject((id)delegateClass, kLS18DelegateOriginalIMPKey,
                                 [NSValue valueWithPointer:original], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else {
        Method ownMethod = class_getInstanceMethod(delegateClass, selector);
        if (!ownMethod || method_getImplementation(ownMethod) == (IMP)LS18GestureDelegateShouldBegin) return;
        original = method_setImplementation(ownMethod, (IMP)LS18GestureDelegateShouldBegin);
        objc_setAssociatedObject((id)delegateClass, kLS18DelegateOriginalIMPKey,
                                 [NSValue valueWithPointer:original], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void LSDisableSliderSubtree(UIView *view) {
    if (!view) return;

    LSInstallHitTestFilterForView(view);
    objc_setAssociatedObject(view, kLS18BlockedSliderViewKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    view.hidden = YES;
    view.alpha = 0.0;
    view.userInteractionEnabled = NO;

    for (UIGestureRecognizer *gesture in view.gestureRecognizers) {
        if ([gesture isKindOfClass:[UIPanGestureRecognizer class]] ||
            [gesture isKindOfClass:[UITapGestureRecognizer class]]) {
            gesture.enabled = NO;
        }
    }

    for (UIView *subview in view.subviews) {
        LSDisableSliderSubtree(subview);
    }
}

static void LSInstallFiltersOnSliderAncestors(UIView *sliderView) {
    UIView *ancestor = sliderView.superview;
    while (ancestor) {
        for (UIGestureRecognizer *gesture in ancestor.gestureRecognizers) {
            LSInstallGestureDelegateFilter(gesture);
            if (LSGestureTargetLooksLikeSlider(gesture)) {
                gesture.enabled = NO;
            }
        }
        ancestor = ancestor.superview;
    }
}

static void LSFindAndDisableSliderViews(UIView *view) {
    if (!view) return;

    BOOL classMatch = LSViewHasSliderClassName(view);
    BOOL textMatch = LSViewHasSliderInstruction(view);

    if (classMatch || textMatch) {
        if (!gSliderViews) gSliderViews = [NSHashTable weakObjectsHashTable];
        [gSliderViews addObject:view];
        LSInstallFiltersOnSliderAncestors(view);
        LSDisableSliderSubtree(view);

        UIView *ancestor = view.superview;
        while (ancestor && !LSViewIsLockScreenView(ancestor)) {
            if (LSViewHasSliderClassName(ancestor)) {
                [gSliderViews addObject:ancestor];
                LSInstallFiltersOnSliderAncestors(ancestor);
                LSDisableSliderSubtree(ancestor);
            }
            ancestor = ancestor.superview;
        }
    }

    NSArray *children = [view.subviews copy];
    for (UIView *subview in children) {
        LSFindAndDisableSliderViews(subview);
    }
}

static void LSDisableNativeSlider(UIView *root) {
    if (!root || !LSIsLockedNow() || gCameraVisible || gPasscodeVisible || gUnlocking) return;
    if (!gSliderViews) gSliderViews = [NSHashTable weakObjectsHashTable];
    [gSliderViews removeAllObjects];
    LSFindAndDisableSliderViews(root);
}

static BOOL LSLabelLooksLikeBattery(UILabel *label) {
    NSString *text = LSLabelText(label);
    if (!text.length) return NO;
    return LSStringContains(text, @"заряд") ||
           LSStringContains(text, @"battery") ||
           LSStringContains(text, @"charge") ||
           LSStringContains(text, @"charging");
}

static BOOL LSViewHasBatteryClassInAncestors(UIView *view) {
    UIView *current = view;
    while (current) {
        NSString *name = NSStringFromClass([current class]);
        if (LSStringContains(name, @"Battery") || LSStringContains(name, @"Charging")) return YES;
        current = current.superview;
    }
    return NO;
}

static void LSCollectBatteryLabels(UIView *view, UIView *dateReference, BOOL allowPercentOnly,
                                  UILabel **bestLabel, NSInteger *bestScore) {
    if (!view || !bestLabel || !bestScore) return;

    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *label = (UILabel *)view;
        if (label != pressHomeLabel && label != (id)dateReference) {
            NSString *text = LSLabelText(label);
            BOOL hasPercent = LSStringContains(text, @"%");
            BOOL hasBatteryWord = LSLabelLooksLikeBattery(label);
            BOOL hasBatteryClass = LSViewHasBatteryClassInAncestors(label);

            if (hasBatteryWord || (hasPercent && (allowPercentOnly || hasBatteryClass))) {
                NSInteger score = 0;
                if (hasBatteryWord) score += 100;
                if (hasPercent) score += 30;
                if (hasBatteryClass) score += 35;
                if (dateReference && LSViewIsDescendantOfView(label, dateReference)) score += 15;
                if (label.hidden) score -= 5;
                if (text.length > 80) score -= 20;

                if (score > *bestScore) {
                    *bestScore = score;
                    *bestLabel = label;
                }
            }
        }
    }

    NSArray *children = [view.subviews copy];
    for (UIView *subview in children) {
        LSCollectBatteryLabels(subview, dateReference, allowPercentOnly, bestLabel, bestScore);
    }
}

static UILabel *LSFindBatteryLabel(UIView *root, UIView *dateReference, BOOL allowPercentOnly) {
    UILabel *bestLabel = nil;
    NSInteger bestScore = 0;
    LSCollectBatteryLabels(root, dateReference, allowPercentOnly, &bestLabel, &bestScore);
    return bestLabel;
}

static void LSFindFallbackDateLabel(UIView *node, UILabel **candidate, CGFloat *candidateFontSize) {
    if (!node || !candidate || !candidateFontSize) return;

    if ([node isKindOfClass:[UILabel class]]) {
        UILabel *label = (UILabel *)node;
        NSString *text = LSLabelText(label);
        if (text.length > 0 && !LSLabelLooksLikeBattery(label) &&
            !LSStringContains(text, @"%") && label.font.pointSize < 35.0) {
            NSCharacterSet *letters = [NSCharacterSet letterCharacterSet];
            BOOL looksLikeDate = [text rangeOfCharacterFromSet:letters].location != NSNotFound;
            if (looksLikeDate && label.font.pointSize < *candidateFontSize) {
                *candidate = label;
                *candidateFontSize = label.font.pointSize;
            }
        }
    }

    NSArray *children = [node.subviews copy];
    for (UIView *child in children) {
        LSFindFallbackDateLabel(child, candidate, candidateFontSize);
    }
}

static UIView *LSFindDateReferenceView(UIView *dateView) {
    if (!dateView) return nil;

    id dateObject = LSSafeValueForKey(dateView, @"_dateLabel");
    if ([dateObject isKindOfClass:[UIView class]]) return (UIView *)dateObject;

    UILabel *candidate = nil;
    CGFloat candidateFontSize = CGFLOAT_MAX;
    LSFindFallbackDateLabel(dateView, &candidate, &candidateFontSize);
    return candidate;
}

static UIView *LSFindBatteryContainerByClass(UIView *root) {
    if (!root) return nil;
    NSString *className = NSStringFromClass([root class]);
    if (LSStringContains(className, @"Battery") || LSStringContains(className, @"Charging")) {
        return root;
    }
    for (UIView *subview in root.subviews) {
        UIView *found = LSFindBatteryContainerByClass(subview);
        if (found) return found;
    }
    return nil;
}

static void LSAlignViewCenterYToDate(UIView *movingView, UIView *dateReference) {
    if (!movingView || !movingView.superview || !dateReference) return;

    movingView.transform = CGAffineTransformIdentity;

    UIView *coordinateView = movingView.window ?: dateReference.window;
    if (!coordinateView) coordinateView = gLockVC.view ?: dateReference.superview;
    if (!coordinateView) return;

    CGRect dateRect = [dateReference convertRect:dateReference.bounds toView:coordinateView];
    if (CGRectIsNull(dateRect) || CGRectIsEmpty(dateRect)) return;

    CGPoint targetPoint = CGPointMake(CGRectGetMidX(dateRect), CGRectGetMidY(dateRect));
    CGPoint targetInMovingSuperview = [coordinateView convertPoint:targetPoint toView:movingView.superview];
    CGPoint newCenter = movingView.center;
    newCenter.y = targetInMovingSuperview.y;
    movingView.center = newCenter;
}

static void LSRepositionBatteryInView(UIView *root, UIView *dateView) {
    if (!dateView) dateView = gDateView;
    if (!dateView) return;

    UIView *dateReference = LSFindDateReferenceView(dateView);
    if (!dateReference) return;

    if (!gLockVC) {
        SBLockScreenManager *manager = [%c(SBLockScreenManager) sharedInstance];
        gLockVC = manager.lockScreenViewController;
    }

    UIView *lockRoot = gLockVC ? gLockVC.view : root;
    if (!lockRoot) return;

    UIWindow *window = lockRoot.window ?: dateView.window;
    BOOL rootIsWindow = [lockRoot isKindOfClass:[UIWindow class]];

    UILabel *batteryLabel = LSFindBatteryLabel(lockRoot, dateReference, !rootIsWindow);
    if (!batteryLabel && window && window != lockRoot) {
        batteryLabel = LSFindBatteryLabel(window, dateReference, NO);
    }

    if (batteryLabel) {
        LSAlignViewCenterYToDate(batteryLabel, dateReference);
        batteryLabel.hidden = gPasscodeVisible || gCameraVisible || gUnlocking;
        return;
    }

    if (!rootIsWindow) {
        UIView *batteryContainer = LSFindBatteryContainerByClass(lockRoot);
        if (batteryContainer && batteryContainer != dateView && batteryContainer != dateReference &&
            !LSViewIsDescendantOfView(dateReference, batteryContainer)) {
            LSAlignViewCenterYToDate(batteryContainer, dateReference);
        }
    }
}

static void LSSetPasscodeVisible(BOOL visible) {
    gPasscodeVisible = visible;
    if (visible) {
        LSSetOverlaysHidden(YES);
    } else if (LSIsLockedNow() && !gCameraVisible && !gUnlocking) {
        UIView *container = nil;
        for (UIWindow *window in [UIApplication sharedApplication].windows) {
            if (window.isKeyWindow) {
                container = window;
                break;
            }
        }
        LSEnsureOverlays(container);
        LSSetOverlaysHidden(NO);
        LSRequestLayoutRefresh();
    }
}

static void LSEnsureOverlays(UIView *container) {
    if (!container) return;

    if (!LSIsLockedNow() || gUnlocking) {
        LSSetOverlaysHidden(YES);
        LSHideLockScreenSystemUI(YES);
        return;
    }

    CGFloat width = CGRectGetWidth(container.bounds);
    CGFloat height = CGRectGetHeight(container.bounds);
    CGFloat centerX = CGRectGetMidX(container.bounds);

    if (!topLockIconView) {
        topLockIconView = [[UIImageView alloc] initWithImage:LSLockIconImage()];
        topLockIconView.contentMode = UIViewContentModeScaleAspectFit;
        topLockIconView.alpha = 0.95;
    }
    if (topLockIconView.superview != container) [container addSubview:topLockIconView];
    topLockIconView.frame = CGRectMake(centerX - 6.0, 2.0, 12.0, 15.0);
    topLockIconView.hidden = gPasscodeVisible || gCameraVisible || gUnlocking;

    if (!customPageControl) {
        customPageControl = [[UIPageControl alloc] initWithFrame:CGRectZero];
        customPageControl.numberOfPages = 2;
        customPageControl.currentPage = 0;
        customPageControl.pageIndicatorTintColor = [[UIColor whiteColor] colorWithAlphaComponent:0.35];
        customPageControl.currentPageIndicatorTintColor = [UIColor whiteColor];
        customPageControl.userInteractionEnabled = NO;
    }
    if (customPageControl.superview != container) [container addSubview:customPageControl];
    customPageControl.frame = CGRectMake(centerX - 17.0, height - 92.0, 34.0, 20.0);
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
    if (pressHomeLabel.superview != container) [container addSubview:pressHomeLabel];
    pressHomeLabel.frame = CGRectMake(8.0, height - 68.0, width - 16.0, 40.0);
    pressHomeLabel.hidden = gPasscodeVisible || gCameraVisible || gUnlocking;
}

static void LSRunLayoutRefresh(void) {
    if (!LSIsLockedNow() || gCameraVisible || gPasscodeVisible || gUnlocking) return;

    if (!gLockVC) {
        SBLockScreenManager *manager = [%c(SBLockScreenManager) sharedInstance];
        gLockVC = manager.lockScreenViewController;
    }

    UIView *root = gLockVC ? gLockVC.view : (UIView *)gDateView;
    if (!root) return;

    LSDisableNativeSlider(root);
    LSRepositionBatteryInView(root, gDateView);
}

static void LSRequestLayoutRefresh(void) {
    if (gLayoutRefreshQueued) return;
    gLayoutRefreshQueued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        gLayoutRefreshQueued = NO;
        LSRunLayoutRefresh();
    });
}

%group LS18UIViewHooks

%hook UIView

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (LSViewIsBlockedSlider(self)) return nil;
    return %orig;
}

%end
%end

%group LS18GlintyHooks

%hook _UIGlintyStringView

- (void)layoutSubviews {
    %orig;
    LSDisableSliderSubtree(self);
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    return nil;
}

%end
%end

%group LS18SliderHooks

%hook SBLockScreenSliderView

- (void)layoutSubviews {
    %orig;
    LSDisableSliderSubtree(self);
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    return nil;
}

%end
%end

%group LS18DateAndLockScreenHooks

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
    LSRequestLayoutRefresh();
}

%end

%hook SBLockScreenView

- (void)layoutSubviews {
    %orig;

    UIView *container = LSScreenContainer(self);
    LSEnsureOverlays(container);
    UIView *root = gLockVC ? gLockVC.view : self;
    LSDisableNativeSlider(self);
    LSRepositionBatteryInView(root, gDateView);
    LSRequestLayoutRefresh();
}

%end

%hook SBLockScreenViewController

- (void)viewDidLayoutSubviews {
    %orig;
    gLockVC = self;

    UIView *container = LSScreenContainer(self.view);
    LSEnsureOverlays(container);
    LSDisableNativeSlider(self.view);
    LSRepositionBatteryInView(self.view, gDateView);
    LSRequestLayoutRefresh();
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
        LSRequestLayoutRefresh();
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
        for (UIWindow *window in [UIApplication sharedApplication].windows) {
            if (window.isKeyWindow) {
                LSEnsureOverlays(window);
                LSSetOverlaysHidden(NO);
                LSRequestLayoutRefresh();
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
    SBLockScreenManager *manager = [%c(SBLockScreenManager) sharedInstance];
    SBBacklightController *backlight = [%c(SBBacklightController) sharedInstance];
    BOOL screenOn = backlight ? backlight.screenIsOn : YES;

    if (!screenOn) {
        %orig;
        return;
    }

    if (!gPasscodeVisible && !gCameraVisible && manager && manager.isUILocked && !gUnlocking) {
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
    for (UIWindow *window in [UIApplication sharedApplication].windows) {
        if (window.isKeyWindow) {
            container = window;
            break;
        }
    }

    LSEnsureOverlays(container);
    LSSetOverlaysHidden(NO);
    LSRequestLayoutRefresh();
}

%end
%end

%ctor {
    @autoreleasepool {
        %init(LS18DateAndLockScreenHooks);
        %init(LS18SpringBoardHooks);
        %init(LS18UIViewHooks);

        if (NSClassFromString(@"_UIGlintyStringView")) {
            %init(LS18GlintyHooks);
        }
        if (NSClassFromString(@"SBLockScreenSliderView")) {
            %init(LS18SliderHooks);
        }
        if (NSClassFromString(@"SBLockScreenCameraController")) {
            %init(LS18CameraHooks);
        }
        if (NSClassFromString(@"SBLockScreenPasscodeView")) {
            %init(LS18PasscodeViewHooks);
        }
        if (NSClassFromString(@"SBUIPasscodeLockViewWithKeypad")) {
            %init(LS18KeypadPasscodeHooks);
        }
    }
}
