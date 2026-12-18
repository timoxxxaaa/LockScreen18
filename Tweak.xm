#import <UIKit/UIKit.h>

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

@interface SpringBoard : UIApplication
@end

static UIPageControl *customPageControl = nil;
static UIImageView *topLockIconView = nil;
static UILabel *pressHomeLabel = nil;

static UIImage *LSLockIconImage(void) {
    CGSize size = CGSizeMake(24.0, 28.0);
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();

    [[UIColor whiteColor] setStroke];
    CGContextSetLineWidth(ctx, 1.8);

    // shackle
    UIBezierPath *shackle = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(6.0, 2.0, 12.0, 12.0) cornerRadius:6.0];
    [shackle setLineWidth:1.8];
    [shackle stroke];

    // body
    UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3.0, 12.0, 18.0, 14.0) cornerRadius:3.0];
    [[UIColor whiteColor] setFill];
    [body fill];

    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

%hook SBFLockScreenDateView

- (void)layoutSubviews {
    %orig;

    UILabel *dateLabel = [self valueForKey:@"_dateLabel"];
    UILabel *timeLabel = nil;

    for (UIView *sub in self.subviews) {
        if ([sub isKindOfClass:[UILabel class]]) {
            UILabel *label = (UILabel *)sub;
            if (label != dateLabel) {
                CGFloat fontSize = label.font.pointSize;
                if (fontSize > 40.0) {
                    timeLabel = label;
                }
            }
        }
    }

    if (!timeLabel) {
        timeLabel = [self valueForKey:@"_timeLabel"];
    }

    if (timeLabel) {
        CGRect frame = timeLabel.frame;
        frame.origin.y -= 30.0;
        timeLabel.frame = frame;

        if ([UIFont respondsToSelector:@selector(systemFontOfSize:weight:)]) {
            timeLabel.font = [UIFont systemFontOfSize:95.0 weight:UIFontWeightBold];
        } else {
            timeLabel.font = [UIFont boldSystemFontOfSize:95.0];
        }
    }

    if (dateLabel) {
        CGRect frame = dateLabel.frame;
        frame.origin.y += 87.0;
        dateLabel.frame = frame;
    }

    if (!topLockIconView) {
        topLockIconView = [[UIImageView alloc] initWithImage:LSLockIconImage()];
        topLockIconView.contentMode = UIViewContentModeScaleAspectFit;
        topLockIconView.alpha = 0.9;
