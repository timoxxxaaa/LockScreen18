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

static UIPageControl *pageControl;
static UIImageView *lockIconView;
static UILabel *unlockLabel;

%hook SBFLockScreenDateView

- (void)layoutSubviews {
    %orig;

    UILabel *timeLabel = [self valueForKey:@"_timeLabel"];
    UILabel *dateLabel = [self valueForKey:@"_dateLabel"];

    if (timeLabel) {
        if ([UIFont respondsToSelector:@selector(systemFontOfSize:weight:)]) {
            timeLabel.font = [UIFont systemFontOfSize:95.0 weight:UIFontWeightBold];
        } else {
            timeLabel.font = [UIFont boldSystemFontOfSize:95.0];
        }

        CGRect frame = timeLabel.frame;
        frame.origin.y -= 30.0;
        timeLabel.frame = frame;
    }

    if (dateLabel) {
        CGRect frame = dateLabel.frame;
        frame.origin.y += 87.0;
        dateLabel.frame = frame;
    }
}

%end

%hook _UIGlintyStringView

- (void)layoutSubviews {
    %orig;
    self.hidden = YES;
    self.alpha = 0.0;
}

- (void)startAnimating {}

- (void)setAnimating:(BOOL)animating {
    %orig(NO);
}

%end

%hook SBLockScreenView

- (void)layoutSubviews {
    %orig;

    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat height = CGRectGetHeight(self.bounds);

    if (!lockIconView) {
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(14.0, 18.0), NO, 0.0);

        UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(2.0, 8.0, 10.0, 8.0) cornerRadius:1.5];
        UIBezierPath *shackle = [UIBezierPath bezierPathWithArcCenter:CGPointMake(7.0, 8.0)
                                                               radius:3.2
                                                           startAngle:M_PI
                                                             endAngle:0.0
                                                            clockwise:YES];
        shackle.lineWidth = 1.6;

        [[UIColor whiteColor] setFill];
        [[UIColor whiteColor] setStroke];
        [body fill];
        [shackle stroke];

        UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();

        lockIconView = [[UIImageView alloc] initWithImage:image];
        lockIconView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:lockIconView];
    }

    lockIconView.frame = CGRectMake((width - 14.0) / 2.0, 2.0, 14.0, 18.0);

    if (!unlockLabel) {
        unlockLabel = [[UILabel alloc] init];
        unlockLabel.text = @"Нажмите кнопку «Домой»,\nчтобы разблокировать";
        unlockLabel.numberOfLines = 2;
        unlockLabel.textAlignment = NSTextAlignmentCenter;
        unlockLabel.textColor = [UIColor whiteColor];

        if ([UIFont respondsToSelector:@selector(systemFontOfSize:weight:)]) {
            unlockLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightRegular];
        } else {
            unlockLabel.font = [UIFont systemFontOfSize:13.5];
        }

        unlockLabel.layer.shadowColor = [UIColor blackColor].CGColor;
        unlockLabel.layer.shadowOffset = CGSizeMake(0.0, 1.0);
        unlockLabel.layer.shadowOpacity = 0.35;
        unlockLabel.layer.shadowRadius = 2.0;

        [self addSubview:unlockLabel];
    }

    unlockLabel.frame = CGRectMake(20.0, height - 81.0, width - 40.0, 36.0);

    if (!pageControl) {
        pageControl = [[UIPageControl alloc] init];
        pageControl.numberOfPages = 3;
        pageControl.currentPage = 1;
        pageControl.userInteractionEnabled = NO;
        pageControl.pageIndicatorTintColor = [UIColor colorWithWhite:1.0 alpha:0.35];
        pageControl.currentPageIndicatorTintColor = [UIColor whiteColor];
        pageControl.transform = CGAffineTransformMakeScale(0.75, 0.75);
        [self addSubview:pageControl];
    }

    pageControl.frame = CGRectMake((width - 80.0) / 2.0, height - 24.0, 80.0, 20.0);
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    %orig;

    CGFloat width = CGRectGetWidth(scrollView.bounds);
    if (width <= 0.0) return;

    CGFloat offsetX = scrollView.contentOffset.x;

    if (offsetX < width * 0.5) {
        pageControl.currentPage = 0;
        unlockLabel.alpha = 0.0;
    } else if (offsetX > width * 1.5) {
        pageControl.currentPage = 2;
        unlockLabel.alpha = 0.0;
    } else {
        pageControl.currentPage = 1;
        unlockLabel.alpha = 1.0 - fabs(offsetX - width) / (width * 0.5);
    }
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    %orig;

    CGFloat width = CGRectGetWidth(scrollView.bounds);
    if (width <= 0.0) return;

    if (scrollView.contentOffset.x >= width * 1.8) {
        SBLockScreenManager *manager = [%c(SBLockScreenManager) sharedInstance];
        if ([manager.lockScreenViewController respondsToSelector:@selector(activateCamera)]) {
            [manager.lockScreenViewController activateCamera];
        }

        [scrollView setContentOffset:CGPointMake(width, 0.0) animated:NO];
        pageControl.currentPage = 1;
        unlockLabel.alpha = 1.0;
    }
}

%end

%hook SpringBoard

- (void)_handleMenuButtonEvent {
    SBLockScreenManager *manager = [%c(SBLockScreenManager) sharedInstance];
    SBBacklightController *backlight = [%c(SBBacklightController) sharedInstance];

    if (manager.isUILocked && backlight.screenIsOn) {
        SBLockScreenView *lockScreenView = manager.lockScreenViewController.lockScreenView;

        if (lockScreenView) {
            [UIView animateWithDuration:0.32
                                  delay:0.0
                                options:UIViewAnimationOptionCurveEaseInOut
                             animations:^{
                lockScreenView.transform = CGAffineTransformMakeTranslation(0.0, -CGRectGetHeight(lockScreenView.bounds));
            } completion:^(BOOL finished) {
                [manager unlockUIFromSource:1 withOptions:nil];
                lockScreenView.transform = CGAffineTransformIdentity;
            }];
            return;
        }
    }

    %orig;
}

%end
