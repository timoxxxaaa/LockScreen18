#import <UIKit/UIKit.h>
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
@property (readonly) BOOL isUILocked;
@property (nonatomic, readonly) SBLockScreenViewController *lockScreenViewController;
- (void)unlockUIFromSource:(int)source withOptions:(id)options;
@end

@interface SBBacklightController : NSObject
+ (instancetype)sharedInstance;
@property (nonatomic, readonly) BOOL screenIsOn;
@end

static UIPageControl *customPageControl = nil;
static UIImageView *topLockIconView = nil;
static UILabel *pressHomeLabel = nil;

// ==================== Дата и время ====================
%hook SBFLockScreenDateView

- (void)layoutSubviews {
    %orig;

    // _timeLabel и _dateLabel существуют на iOS 7–9
    UILabel *timeLabel = [self valueForKey:@"_timeLabel"];
    UILabel *dateLabel = [self valueForKey:@"_dateLabel"];

    if (timeLabel) {
        // Шрифт ~95 bold + смещение вверх на 30
        if ([UIFont respondsToSelector:@selector(systemFontOfSize:weight:)]) {
            timeLabel.font = [UIFont systemFontOfSize:95.0 weight:UIFontWeightBold];
        } else {
            timeLabel.font = [UIFont boldSystemFontOfSize:95.0];
        }

        CGRect f = timeLabel.frame;
        f.origin.y -= 30.0;          // время выше на 30
        timeLabel.frame = f;
    }

    if (dateLabel) {
        CGRect f = dateLabel.frame;
        f.origin.y += 87.0;          // дата ниже на 87
        dateLabel.frame = f;
    }
}

%end

// ==================== Скрываем оригинальный Slide to Unlock ====================
%hook _UIGlintyStringView

- (void)layoutSubviews {
    %orig;
    self.hidden = YES;
    self.alpha = 0.0;
}

- (void)startAnimating {
    // ничего не делаем
}

- (void)setAnimating:(BOOL)arg1 {
    %orig(NO);
}

%end

// ==================== Основной Lock Screen View ====================
%hook SBLockScreenView

- (void)layoutSubviews {
    %orig;

    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;

    // --- Замок сверху ---
    if (!topLockIconView) {
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(14, 18), NO, 0.0);
        UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(2, 8, 10, 8) cornerRadius:1.5];
        UIBezierPath *shackle = [UIBezierPath bezierPathWithArcCenter:CGPointMake(7, 8)
                                                               radius:3.2
                                                           startAngle:M_PI
                                                             endAngle:0
                                                            clockwise:YES];
        shackle.lineWidth = 1.6;
        [[UIColor whiteColor] setFill];
        [[UIColor whiteColor] setStroke];
        [body fill];
        [shackle stroke];
        UIImage *lockImg = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();

        topLockIconView = [[UIImageView alloc] initWithImage:lockImg];
        topLockIconView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:topLockIconView];
    }
    topLockIconView.frame = CGRectMake((w - 14.0) / 2.0, 2.0, 14.0, 18.0);

    // --- Текст "Нажмите Home" (высота -45 от низа) ---
    if (!pressHomeLabel) {
        pressHomeLabel = [[UILabel alloc] init];
        pressHomeLabel.text = @"Нажмите кнопку «Домой»,\nчтобы разблокировать";
        pressHomeLabel.numberOfLines = 2;
        pressHomeLabel.textAlignment = NSTextAlignmentCenter;

        if ([UIFont respondsToSelector:@selector(systemFontOfSize:weight:)]) {
            pressHomeLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightRegular];
        } else {
            pressHomeLabel.font = [UIFont systemFontOfSize:13.5];
        }

        pressHomeLabel.textColor = [UIColor whiteColor];
        pressHomeLabel.layer.shadowColor = [UIColor blackColor].CGColor;
        pressHomeLabel.layer.shadowOffset = CGSizeMake(0, 1);
        pressHomeLabel.layer.shadowOpacity = 0.35;
        pressHomeLabel.layer.shadowRadius = 2.0;
        [self addSubview:pressHomeLabel];
    }
    // -45 от нижнего края (как ты просил)
    pressHomeLabel.frame = CGRectMake(20.0, h - 45.0 - 36.0, w - 40.0, 36.0);

    // --- Page Control (3 точки) ---
    if (!customPageControl) {
        customPageControl = [[UIPageControl alloc] init];
        customPageControl.numberOfPages = 3;
        customPageControl.currentPage = 1;
        customPageControl.userInteractionEnabled = NO;
        customPageControl.pageIndicatorTintColor = [UIColor colorWithWhite:1.0 alpha:0.35];
        customPageControl.currentPageIndicatorTintColor = [UIColor whiteColor];
        customPageControl.transform = CGAffineTransformMakeScale(0.75, 0.75);
        [self addSubview:customPageControl];
    }
    customPageControl.frame = CGRectMake((w - 80.0) / 2.0, h - 24.0, 80.0, 20.0);
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    %orig;

    CGFloat w = scrollView.bounds.size.width;
    if (w <= 0) return;

    CGFloat offsetX = scrollView.contentOffset.x;

    if (offsetX < w * 0.5) {
        customPageControl.currentPage = 0;
        pressHomeLabel.alpha = 0.0;
    } else if (offsetX > w * 1.5) {
        customPageControl.currentPage = 2;
        pressHomeLabel.alpha = 0.0;
    } else {
        customPageControl.currentPage = 1;
        pressHomeLabel.alpha = 1.0 - fabs(offsetX - w) / (w * 0.5);
    }
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    %orig;

    CGFloat w = scrollView.bounds.size.width;
    if (w <= 0) return;

    if (scrollView.contentOffset.x >= w * 1.8) {
        SBLockScreenManager *lsManager = [%c(SBLockScreenManager) sharedInstance];
        if (lsManager.lockScreenViewController &&
            [lsManager.lockScreenViewController respondsToSelector:@selector(activateCamera)]) {
            [lsManager.lockScreenViewController activateCamera];
        }
        [scrollView setContentOffset:CGPointMake(w, 0) animated:NO];
        customPageControl.currentPage = 1;
        pressHomeLabel.alpha = 1.0;
    }
}

%end

// ==================== Home = Unlock с анимацией ====================
%hook SpringBoard

- (void)_handleMenuButtonEvent {
    SBLockScreenManager *lsManager = [%c(SBLockScreenManager) sharedInstance];
    SBBacklightController *blController = [%c(SBBacklightController) sharedInstance];

    if (lsManager && lsManager.isUILocked &&
        blController && blController.screenIsOn) {

        SBLockScreenView *lsView = nil;
        if (lsManager.lockScreenViewController) {
            lsView = lsManager.lockScreenViewController.lockScreenView;
        }

        if (lsView) {
            [UIView animateWithDuration:0.32
                                  delay:0.0
                                options:UIViewAnimationOptionCurveEaseInOut
                             animations:^{
                lsView.transform = CGAffineTransformMakeTranslation(0, -lsView.bounds.size.height);
            } completion:^(BOOL finished) {
                [lsManager unlockUIFromSource:1 withOptions:nil];
                lsView.transform = CGAffineTransformIdentity;
            }];
            return;
        }
    }
    %orig;
}

%end
