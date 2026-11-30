#import "../Headers/AxsOpenSplitWindow.h"
#import "../Headers/AxsOpenSplitConfig.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>

static const CGFloat axs_opensplit_defaultScale = 0.62;
static BOOL axs_opensplit_validPoint(CGPoint p) { return isfinite(p.x) && isfinite(p.y); }
static BOOL axs_opensplit_validRect(CGRect r) {
    return axs_opensplit_validPoint(r.origin) && isfinite(r.size.width) &&
        isfinite(r.size.height) && r.size.width > 0 && r.size.height > 0 &&
        isfinite(r.origin.x + r.size.width) && isfinite(r.origin.y + r.size.height);
}
static BOOL axs_opensplit_validScene(CGSize s) {
    return isfinite(s.width) && isfinite(s.height) && s.width >= 64 &&
        s.height >= 64 && s.width <= 4096 && s.height <= 4096;
}
static CGFloat axs_opensplit_limit(CGFloat n, CGFloat lo, CGFloat hi) {
    return fmin(fmax(isfinite(n) ? n : lo, lo), hi);
}
static BOOL axs_opensplit_number(id object, double lo, double hi, double *out) {
    if (![object isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)object) == CFBooleanGetTypeID()) return NO;
    double n = [object doubleValue];
    if (!isfinite(n) || n < lo || n > hi) return NO;
    *out = n;
    return YES;
}

// Only the ring's actual regions hit-test; its clear interior never covers the app.
@interface AxsOpenSplitChromeView : UIView
@end
@implementation AxsOpenSplitChromeView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}
@end

@interface AxsOpenSplitInteractionRegion : UIView
@property(nonatomic,copy) BOOL (^axs_opensplit_activation)(void);
@end
@implementation AxsOpenSplitInteractionRegion
- (BOOL)accessibilityActivate {
    return self.axs_opensplit_activation ? self.axs_opensplit_activation() : NO;
}
@end

@interface AxsOpenSplitWindow () <UIGestureRecognizerDelegate>
@property(nonatomic,copy,readwrite) NSString *bundleIdentifier;
@property(nonatomic,readwrite) CGSize sceneSize;
@property(nonatomic,readwrite) UIInterfaceOrientation sceneOrientation;
@property(nonatomic,readwrite,getter=isMini) BOOL mini;
@property(nonatomic,strong) AxsOpenSplitChromeView *axs_opensplit_chrome;
@property(nonatomic,strong) UIView *axs_opensplit_viewport;
@property(nonatomic,strong) UIView *axs_opensplit_sceneHost;
@property(nonatomic,strong) UIView *axs_opensplit_presentation;
@property(nonatomic,strong) AxsOpenSplitInteractionRegion *axs_opensplit_miniCover;
@property(nonatomic,strong) UILabel *axs_opensplit_miniLabel;
@property(nonatomic,copy) NSArray<AxsOpenSplitInteractionRegion *> *axs_opensplit_regions;
@property(nonatomic,strong) UIPinchGestureRecognizer *axs_opensplit_pinch;
@property(nonatomic,weak) UIGestureRecognizer *axs_opensplit_activeGesture;
@property(nonatomic) BOOL axs_opensplit_focused;
@property(nonatomic) BOOL axs_opensplit_clamping;
@property(nonatomic) CGRect axs_opensplit_constraintBounds;
@property(nonatomic) CGFloat axs_opensplit_restoreScale;
@property(nonatomic) CGPoint axs_opensplit_restoreCenter;
@property(nonatomic) CGFloat axs_opensplit_gestureScale;
@property(nonatomic) CGPoint axs_opensplit_gestureCenter;
@property(nonatomic) CGPoint axs_opensplit_anchor;
@property(nonatomic) CGPoint axs_opensplit_pinchOffset;
@end

@implementation AxsOpenSplitWindow
- (instancetype)initWithBundleIdentifier:(NSString *)bundleIdentifier sceneSize:(CGSize)size {
    if (!axs_opensplit_validScene(size)) size = UIScreen.mainScreen.bounds.size;
    if (!axs_opensplit_validScene(size)) size = CGSizeMake(430, 932);
    CGFloat initialScale = axs_opensplit_initialScale();
    if (!isfinite(initialScale)) initialScale = axs_opensplit_defaultScale;
    initialScale = axs_opensplit_limit(initialScale, 0.2, 1.0);
    self = [super initWithFrame:CGRectMake(0, 0, size.width * initialScale,
                                          size.height * initialScale)];
    if (!self) return nil;
    NSAssert(NSThread.isMainThread, @"OpenSplit UI requires main thread");
    _bundleIdentifier = [bundleIdentifier copy];
    _sceneSize = size;
    _sceneOrientation = size.width > size.height ? UIInterfaceOrientationLandscapeRight : UIInterfaceOrientationPortrait;
    _axs_opensplit_restoreScale = initialScale;
    self.backgroundColor = UIColor.clearColor;
    self.opaque = NO;
    self.multipleTouchEnabled = YES;
    self.clipsToBounds = NO;
    self.layer.shadowColor = UIColor.blackColor.CGColor;
    self.layer.shadowOffset = CGSizeMake(0, 4);
    self.layer.shadowRadius = 12;
    self.layer.shadowOpacity = 0.25;
    _axs_opensplit_chrome = [[AxsOpenSplitChromeView alloc] initWithFrame:CGRectZero];
    _axs_opensplit_chrome.multipleTouchEnabled = YES;
    [self addSubview:_axs_opensplit_chrome];
    _axs_opensplit_viewport = [[UIView alloc] initWithFrame:self.bounds];
    _axs_opensplit_viewport.backgroundColor = UIColor.clearColor;
    _axs_opensplit_viewport.clipsToBounds = YES;
    _axs_opensplit_viewport.layer.cornerRadius = 12;
    [self addSubview:_axs_opensplit_viewport];
    _axs_opensplit_sceneHost = [[UIView alloc] initWithFrame:(CGRect){CGPointZero, size}];
    _axs_opensplit_sceneHost.backgroundColor = UIColor.clearColor;
    [_axs_opensplit_viewport addSubview:_axs_opensplit_sceneHost];
    [self axs_opensplit_buildRegions];
    _axs_opensplit_miniCover = [[AxsOpenSplitInteractionRegion alloc] initWithFrame:self.bounds];
    _axs_opensplit_miniCover.hidden = YES;
    _axs_opensplit_miniCover.multipleTouchEnabled = YES;
    _axs_opensplit_miniCover.isAccessibilityElement = YES;
    _axs_opensplit_miniCover.accessibilityTraits = UIAccessibilityTraitButton;
    _axs_opensplit_miniCover.accessibilityHint = @"双击恢复分屏窗口；拖动移动";
    __weak typeof(self) weakSelf = self;
    _axs_opensplit_miniCover.axs_opensplit_activation = ^BOOL {
        [weakSelf axs_opensplit_toggleMini]; return weakSelf != nil;
    };
    [self addSubview:_axs_opensplit_miniCover];
    [self axs_opensplit_installPanAndTap:_axs_opensplit_miniCover resize:NO action:@selector(axs_opensplit_miniTap:) rotate:NO];
    _axs_opensplit_miniLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _axs_opensplit_miniLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    _axs_opensplit_miniLabel.textColor = UIColor.whiteColor;
    _axs_opensplit_miniLabel.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.65];
    _axs_opensplit_miniLabel.textAlignment = NSTextAlignmentCenter;
    _axs_opensplit_miniLabel.layer.cornerRadius = 5;
    _axs_opensplit_miniLabel.clipsToBounds = YES;
    _axs_opensplit_miniLabel.userInteractionEnabled = NO;
    [_axs_opensplit_miniCover addSubview:_axs_opensplit_miniLabel];
    _axs_opensplit_pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(axs_opensplit_pinchChanged:)];
    _axs_opensplit_pinch.delegate = self;
    [self addGestureRecognizer:_axs_opensplit_pinch];
    [self axs_opensplit_setTitle:bundleIdentifier];
    [self setNeedsLayout];
    return self;
}

- (void)axs_opensplit_installPanAndTap:(UIView *)region resize:(BOOL)resize action:(SEL)action rotate:(BOOL)rotate {
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self
        action:resize ? @selector(axs_opensplit_resizePan:) : @selector(axs_opensplit_movePan:)];
    pan.maximumNumberOfTouches = 1;
    pan.delegate = self;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:action];
    tap.delegate = self;
    [tap requireGestureRecognizerToFail:pan];
    [region addGestureRecognizer:pan];
    [region addGestureRecognizer:tap];
    if (rotate) {
        UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(axs_opensplit_rotatePress:)];
        press.minimumPressDuration = 0.35;
        press.allowableMovement = 8;
        press.delegate = self;
        [tap requireGestureRecognizerToFail:press];
        [region addGestureRecognizer:press];
    }
}

- (void)axs_opensplit_buildRegions {
    NSMutableArray *regions = [NSMutableArray arrayWithCapacity:8];
    __weak typeof(self) weakSelf = self;
    for (NSUInteger i = 0; i < 8; i++) {
        AxsOpenSplitInteractionRegion *region = [[AxsOpenSplitInteractionRegion alloc] initWithFrame:CGRectZero];
        BOOL blue = i >= 4, green = i == 0 || i == 2;
        UIColor *color = blue ? UIColor.systemBlueColor : green ? UIColor.systemGreenColor : UIColor.systemOrangeColor;
        region.backgroundColor = [color colorWithAlphaComponent:blue ? 0.55 : 0.35];
        region.multipleTouchEnabled = YES;
        region.isAccessibilityElement = YES;
        region.accessibilityTraits = UIAccessibilityTraitButton;
        region.accessibilityLabel = blue ? @"蓝色缩放条" : green ? @"绿色全屏条" : @"黄色关闭条";
        region.accessibilityHint = blue ? @"双击切换小窗；拖动等比缩放" : green ? @"双击返回全屏；长按旋转；拖动移动" : @"双击关闭浮窗，不结束应用进程；拖动移动";
        region.axs_opensplit_activation = ^BOOL {
            AxsOpenSplitWindow *owner = weakSelf;
            if (!owner) return NO;
            if (blue) [owner axs_opensplit_toggleMini];
            else if (green) [owner axs_opensplit_requestFullscreen];
            else [owner axs_opensplit_requestClose];
            return YES;
        };
        if (green) region.accessibilityCustomActions = @[[[UIAccessibilityCustomAction alloc] initWithName:@"旋转窗口" target:self selector:@selector(axs_opensplit_accessibilityRotate:)]];
        [self axs_opensplit_installPanAndTap:region resize:blue
            action:blue ? @selector(axs_opensplit_miniTap:) : green ? @selector(axs_opensplit_fullscreenTap:) : @selector(axs_opensplit_closeTap:) rotate:green];
        [self.axs_opensplit_chrome addSubview:region];
        [regions addObject:region];
    }
    self.axs_opensplit_regions = regions;
}

- (CGFloat)axs_opensplit_visualScale {
    CGFloat scale = fmin(self.bounds.size.width / self.sceneSize.width, self.bounds.size.height / self.sceneSize.height);
    // A small safe area may fit below the normal gesture minimum; render that exact fit.
    return axs_opensplit_limit(scale, 0.01, 3.0);
}
- (CGRect)axs_opensplit_effectiveBounds {
    CGRect bounds = self.axs_opensplit_constraintBounds;
    if (!axs_opensplit_validRect(bounds)) bounds = self.superview.bounds;
    if (!axs_opensplit_validRect(bounds)) bounds = self.window.screen.bounds;
    if (!axs_opensplit_validRect(bounds)) bounds = UIScreen.mainScreen.bounds;
    return axs_opensplit_validRect(bounds) ? bounds : CGRectMake(0, 0, 430, 932);
}
- (CGFloat)axs_opensplit_touchThickness {
    return fmax(fmax([self axs_opensplit_visualScale] * 30, 10), 15);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat scale = [self axs_opensplit_visualScale];
    CGSize visual = CGSizeMake(self.sceneSize.width * scale, self.sceneSize.height * scale);
    CGRect content = CGRectMake((self.bounds.size.width - visual.width) / 2,
                               (self.bounds.size.height - visual.height) / 2, visual.width, visual.height);
    self.axs_opensplit_viewport.frame = content;
    self.axs_opensplit_sceneHost.bounds = (CGRect){CGPointZero, self.sceneSize};
    self.axs_opensplit_sceneHost.transform = CGAffineTransformMakeScale(scale, scale);
    self.axs_opensplit_sceneHost.center = CGPointMake(visual.width / 2, visual.height / 2);
    self.axs_opensplit_presentation.frame = (CGRect){CGPointZero, self.sceneSize};
    CGFloat thickness = [self axs_opensplit_touchThickness];
    CGRect ring = CGRectInset(content, -thickness / 2, -thickness / 2);
    self.axs_opensplit_chrome.frame = ring;
    CGFloat w = ring.size.width, h = ring.size.height;
    CGFloat cw = fmin(fmax(w * 0.15, thickness), w / 2);
    CGFloat ch = fmin(fmax(h * 0.15, thickness), h / 2);
    NSArray<NSValue *> *frames = @[
        [NSValue valueWithCGRect:CGRectMake(cw, 0, fmax(w - 2 * cw, 0), thickness)],
        [NSValue valueWithCGRect:CGRectMake(cw, h - thickness, fmax(w - 2 * cw, 0), thickness)],
        [NSValue valueWithCGRect:CGRectMake(0, ch, thickness, fmax(h - 2 * ch, 0))],
        [NSValue valueWithCGRect:CGRectMake(w - thickness, ch, thickness, fmax(h - 2 * ch, 0))],
        [NSValue valueWithCGRect:CGRectMake(0, 0, cw, ch)],
        [NSValue valueWithCGRect:CGRectMake(w - cw, 0, cw, ch)],
        [NSValue valueWithCGRect:CGRectMake(0, h - ch, cw, ch)],
        [NSValue valueWithCGRect:CGRectMake(w - cw, h - ch, cw, ch)]];
    [self.axs_opensplit_regions enumerateObjectsUsingBlock:^(UIView *region, NSUInteger index, BOOL *stop) {
        (void)stop; region.frame = frames[index].CGRectValue;
    }];
    self.axs_opensplit_chrome.hidden = self.mini;
    self.axs_opensplit_viewport.userInteractionEnabled = !self.mini;
    self.axs_opensplit_miniCover.hidden = !self.mini;
    self.axs_opensplit_miniCover.frame = content;
    self.axs_opensplit_miniLabel.frame = CGRectMake(4, fmax(0, visual.height - 24), fmax(0, visual.width - 8), 20);
    self.axs_opensplit_viewport.layer.borderWidth = self.axs_opensplit_focused ? 1.5 : 0;
    self.axs_opensplit_viewport.layer.borderColor = [UIColor.systemBlueColor colorWithAlphaComponent:0.7].CGColor;
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:content cornerRadius:12].CGPath;
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.mini) return [super pointInside:point withEvent:event];
    return CGRectContainsPoint(CGRectInset(self.bounds, -[self axs_opensplit_touchThickness] / 2,
                                         -[self axs_opensplit_touchThickness] / 2), point);
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    // Observe focus without installing a recognizer over the remote view or replacing its hit.
    if (hit && event && event.type == UIEventTypeTouches && !self.axs_opensplit_focused)
        [self axs_opensplit_requestFocus];
    return hit == self ? nil : hit;
}
- (void)axs_opensplit_attachPresentationView:(UIView *)view {
    NSAssert(NSThread.isMainThread, @"OpenSplit UI requires main thread");
    if (!view || view == self || [self isDescendantOfView:view] ||
        view == self.axs_opensplit_viewport || view == self.axs_opensplit_sceneHost || view == self.axs_opensplit_chrome) return;
    if (self.axs_opensplit_presentation != view) {
        [self.axs_opensplit_presentation removeFromSuperview];
        self.axs_opensplit_presentation = view;
        [self.axs_opensplit_sceneHost addSubview:view];
    }
    view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    view.frame = (CGRect){CGPointZero, self.sceneSize};
    [self setNeedsLayout];
}
- (void)axs_opensplit_setTitle:(NSString *)title {
    NSString *safe = [title isKindOfClass:NSString.class] && title.length ? title : self.bundleIdentifier;
    self.axs_opensplit_miniLabel.text = safe;
    self.axs_opensplit_miniCover.accessibilityLabel = [safe stringByAppendingString:@"，小窗，恢复分屏"];
    self.accessibilityIdentifier = [@"com.axs.opensplit.window." stringByAppendingString:self.bundleIdentifier];
}
- (void)axs_opensplit_setFocused:(BOOL)focused {
    self.axs_opensplit_focused = focused;
    self.layer.shadowOpacity = focused ? 0.4 : 0.25;
    [self setNeedsLayout];
}
- (void)axs_opensplit_requestFocus {
    [self.delegate axs_opensplit_windowRequestsFocus:self];
}
- (void)axs_opensplit_requestClose {
    [self axs_opensplit_requestFocus];
    [self.delegate axs_opensplit_windowRequestsClose:self];
}
- (void)axs_opensplit_requestFullscreen {
    [self axs_opensplit_requestFocus];
    [self.delegate axs_opensplit_windowRequestsFullscreen:self];
}
- (void)axs_opensplit_changed {
    [self.delegate axs_opensplit_windowDidChangeLayout:self];
}
- (void)axs_opensplit_setScale:(CGFloat)scale center:(CGPoint)center {
    if (!axs_opensplit_validPoint(center)) return;
    // Gesture handlers enforce .2 for normal resizing; restoring a screen-fitted layout may be smaller.
    scale = axs_opensplit_limit(scale, 0.01, 3);
    self.bounds = CGRectMake(0, 0, self.sceneSize.width * scale, self.sceneSize.height * scale);
    self.center = center;
    [self setNeedsLayout];
    [self layoutIfNeeded];
}
- (void)axs_opensplit_clamp {
    if (self.axs_opensplit_clamping) return;
    self.axs_opensplit_clamping = YES;
    CGRect bounds = [self axs_opensplit_effectiveBounds];
    CGFloat scale = [self axs_opensplit_visualScale];
    // Solve for the *resulting* rim thickness, not the previous oversized scale.
    // content*s + max(30*s, 15) must fit both screen dimensions.
    CGFloat fit = self.mini ? fmin(bounds.size.width / self.sceneSize.width,
                                   bounds.size.height / self.sceneSize.height) :
        fmin(fmin(fmax(bounds.size.width - 15, 0) / self.sceneSize.width,
                  bounds.size.width / (self.sceneSize.width + 30)),
             fmin(fmax(bounds.size.height - 15, 0) / self.sceneSize.height,
                  bounds.size.height / (self.sceneSize.height + 30)));
    scale = axs_opensplit_limit(fmin(scale, fit), 0.01, 3);
    self.bounds = CGRectMake(0, 0, self.sceneSize.width * scale, self.sceneSize.height * scale);
    CGFloat padding = self.mini ? 0 : fmax(scale * 30, 15) / 2;
    CGSize size = self.bounds.size;
    CGPoint center = self.center;
    if (!axs_opensplit_validPoint(center)) center = CGPointMake(CGRectGetMidX(bounds), CGRectGetMidY(bounds));
    CGFloat minX = CGRectGetMinX(bounds) + size.width / 2 + padding;
    CGFloat maxX = CGRectGetMaxX(bounds) - size.width / 2 - padding;
    CGFloat minY = CGRectGetMinY(bounds) + size.height / 2 + padding;
    CGFloat maxY = CGRectGetMaxY(bounds) - size.height / 2 - padding;
    center.x = minX <= maxX ? axs_opensplit_limit(center.x, minX, maxX) : CGRectGetMidX(bounds);
    center.y = minY <= maxY ? axs_opensplit_limit(center.y, minY, maxY) : CGRectGetMidY(bounds);
    self.center = center;
    self.axs_opensplit_clamping = NO;
    [self setNeedsLayout];
}
- (void)axs_opensplit_constrainToBounds:(CGRect)bounds {
    if (!axs_opensplit_validRect(bounds)) return;
    CGRect old = self.frame;
    self.axs_opensplit_constraintBounds = bounds;
    [self axs_opensplit_clamp];
    if (!CGRectEqualToRect(old, self.frame)) [self axs_opensplit_changed];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    if (recognizer == self.axs_opensplit_pinch && !self.mini) {
        // Pinch the colored rim, not the app. Its own maps/photos/scroll gestures stay native.
        return ![touch.view isDescendantOfView:self.axs_opensplit_viewport];
    }
    return YES;
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)recognizer {
    return !self.axs_opensplit_activeGesture || self.axs_opensplit_activeGesture == recognizer;
}
- (BOOL)axs_opensplit_beginGesture:(UIGestureRecognizer *)gesture {
    if (self.axs_opensplit_activeGesture && self.axs_opensplit_activeGesture != gesture) return NO;
    self.axs_opensplit_activeGesture = gesture;
    self.axs_opensplit_gestureScale = [self axs_opensplit_visualScale];
    self.axs_opensplit_gestureCenter = self.center;
    [self axs_opensplit_requestFocus];
    return YES;
}
- (void)axs_opensplit_finishGesture:(UIGestureRecognizer *)gesture {
    if (self.axs_opensplit_activeGesture != gesture) return;
    if (gesture.state == UIGestureRecognizerStateEnded || gesture.state == UIGestureRecognizerStateCancelled ||
        gesture.state == UIGestureRecognizerStateFailed) {
        self.axs_opensplit_activeGesture = nil;
        [self axs_opensplit_clamp];
        [self axs_opensplit_changed];
    }
}
- (void)axs_opensplit_movePan:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan && ![self axs_opensplit_beginGesture:pan]) return;
    if (self.axs_opensplit_activeGesture != pan) return;
    CGPoint delta = [pan translationInView:self.superview];
    if (axs_opensplit_validPoint(delta)) {
        self.center = CGPointMake(self.axs_opensplit_gestureCenter.x + delta.x,
                                  self.axs_opensplit_gestureCenter.y + delta.y);
        [self axs_opensplit_clamp];
    }
    [self axs_opensplit_finishGesture:pan];
}
- (void)axs_opensplit_resizePan:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan) {
        if (![self axs_opensplit_beginGesture:pan]) return;
        NSUInteger corner = [self.axs_opensplit_regions indexOfObject:(id)pan.view];
        CGFloat sx = corner == 4 || corner == 6 ? -1 : 1;
        CGFloat sy = corner == 4 || corner == 5 ? -1 : 1;
        self.axs_opensplit_pinchOffset = CGPointMake(sx, sy);
        self.axs_opensplit_anchor = CGPointMake(self.center.x - sx * self.bounds.size.width / 2,
                                               self.center.y - sy * self.bounds.size.height / 2);
    }
    if (self.axs_opensplit_activeGesture != pan) return;
    CGPoint delta = [pan translationInView:self.superview];
    CGPoint signs = self.axs_opensplit_pinchOffset;
    CGFloat dx = signs.x * self.sceneSize.width, dy = signs.y * self.sceneSize.height;
    CGFloat scale = self.axs_opensplit_gestureScale + (delta.x * dx + delta.y * dy) / (dx * dx + dy * dy);
    scale = axs_opensplit_limit(scale, 0.2, 3);
    CGPoint center = CGPointMake(self.axs_opensplit_anchor.x + signs.x * self.sceneSize.width * scale / 2,
                                 self.axs_opensplit_anchor.y + signs.y * self.sceneSize.height * scale / 2);
    [self axs_opensplit_setScale:scale center:center];
    [self axs_opensplit_clamp];
    [self axs_opensplit_finishGesture:pan];
}
- (void)axs_opensplit_pinchChanged:(UIPinchGestureRecognizer *)pinch {
    CGPoint centroid = [pinch locationInView:self.superview];
    if (pinch.state == UIGestureRecognizerStateBegan) {
        if (![self axs_opensplit_beginGesture:pinch]) return;
        CGFloat scale = self.axs_opensplit_gestureScale;
        self.axs_opensplit_pinchOffset = CGPointMake((self.center.x - centroid.x) / scale,
                                                    (self.center.y - centroid.y) / scale);
    }
    if (self.axs_opensplit_activeGesture != pinch) return;
    CGFloat scale = axs_opensplit_limit(self.axs_opensplit_gestureScale * pinch.scale, self.mini ? 0.01 : 0.2, self.mini ? 0.35 : 3);
    CGPoint center = CGPointMake(centroid.x + self.axs_opensplit_pinchOffset.x * scale,
                                 centroid.y + self.axs_opensplit_pinchOffset.y * scale);
    [self axs_opensplit_setScale:scale center:center];
    [self axs_opensplit_clamp];
    [self axs_opensplit_finishGesture:pinch];
}
- (void)axs_opensplit_miniTap:(UITapGestureRecognizer *)tap {
    if (tap.state == UIGestureRecognizerStateRecognized) [self axs_opensplit_toggleMini];
}
- (void)axs_opensplit_fullscreenTap:(UITapGestureRecognizer *)tap {
    if (tap.state == UIGestureRecognizerStateRecognized) [self axs_opensplit_requestFullscreen];
}
- (void)axs_opensplit_closeTap:(UITapGestureRecognizer *)tap {
    if (tap.state == UIGestureRecognizerStateRecognized) [self axs_opensplit_requestClose];
}
- (void)axs_opensplit_toggleMini {
    if (self.axs_opensplit_activeGesture) return;
    [self axs_opensplit_requestFocus];
    CGFloat target;
    CGPoint center;
    if (!self.mini) {
        self.axs_opensplit_restoreScale = [self axs_opensplit_visualScale];
        self.axs_opensplit_restoreCenter = self.center;
        target = fmin(0.18, 140 / fmax(self.sceneSize.width, self.sceneSize.height));
        center = self.center;
        self.mini = YES;
    } else {
        target = self.axs_opensplit_restoreScale;
        center = self.axs_opensplit_restoreCenter;
        self.mini = NO;
    }
    [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0 : 0.2 delay:0
        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
        animations:^{
            [self axs_opensplit_setScale:target center:center];
            [self axs_opensplit_clamp];
            [self layoutIfNeeded];
        } completion:nil];
    [self axs_opensplit_changed];
}
- (void)axs_opensplit_rotatePress:(UILongPressGestureRecognizer *)press {
    if (press.state == UIGestureRecognizerStateBegan) [self axs_opensplit_rotate];
}
- (BOOL)axs_opensplit_accessibilityRotate:(UIAccessibilityCustomAction *)action {
    (void)action;
    if (self.mini || self.axs_opensplit_activeGesture) return NO;
    [self axs_opensplit_rotate];
    return YES;
}
- (void)axs_opensplit_rotate {
    if (self.mini || self.axs_opensplit_activeGesture) return;
    [self axs_opensplit_requestFocus];
    CGFloat scale = [self axs_opensplit_visualScale];
    CGPoint center = self.center;
    // Original owner's table: 1 -> 3 -> 2 -> 4 -> 1 (UIKit interface orientations).
    switch (self.sceneOrientation) {
        case UIInterfaceOrientationPortrait: self.sceneOrientation = UIInterfaceOrientationLandscapeLeft; break;
        case UIInterfaceOrientationLandscapeLeft: self.sceneOrientation = UIInterfaceOrientationPortraitUpsideDown; break;
        case UIInterfaceOrientationPortraitUpsideDown: self.sceneOrientation = UIInterfaceOrientationLandscapeRight; break;
        default: self.sceneOrientation = UIInterfaceOrientationPortrait; break;
    }
    self.sceneSize = CGSizeMake(self.sceneSize.height, self.sceneSize.width);
    [self axs_opensplit_setScale:scale center:center];
    [self axs_opensplit_clamp];
    [self.delegate axs_opensplit_window:self requestsContentSize:self.sceneSize orientation:self.sceneOrientation];
    [self axs_opensplit_changed];
}

- (NSDictionary *)axs_opensplit_layoutRepresentation {
    CGRect area = [self axs_opensplit_effectiveBounds];
    CGPoint center = self.center;
    if (!axs_opensplit_validPoint(center)) center = CGPointMake(CGRectGetMidX(area), CGRectGetMidY(area));
    CGPoint restore = self.mini ? self.axs_opensplit_restoreCenter : center;
    CGFloat restoreScale = self.mini ? self.axs_opensplit_restoreScale : [self axs_opensplit_visualScale];
    if (!axs_opensplit_validPoint(restore)) restore = center;
    return @{@"version": @1, @"bundleIdentifier": self.bundleIdentifier,
        @"sceneWidth": @(self.sceneSize.width), @"sceneHeight": @(self.sceneSize.height),
        @"orientation": @(self.sceneOrientation), @"mini": @(self.mini),
        @"scale": @([self axs_opensplit_visualScale]),
        @"centerX": @((center.x - area.origin.x) / area.size.width),
        @"centerY": @((center.y - area.origin.y) / area.size.height),
        @"restoreScale": @(axs_opensplit_limit(restoreScale, 0.01, 3)),
        @"restoreCenterX": @((restore.x - area.origin.x) / area.size.width),
        @"restoreCenterY": @((restore.y - area.origin.y) / area.size.height)};
}
- (void)axs_opensplit_applyLayoutRepresentation:(NSDictionary *)layout {
    NSAssert(NSThread.isMainThread, @"OpenSplit UI requires main thread");
    if (![layout isKindOfClass:NSDictionary.class] || self.axs_opensplit_activeGesture) return;
    if (![layout[@"bundleIdentifier"] isKindOfClass:NSString.class] ||
        ![layout[@"bundleIdentifier"] isEqualToString:self.bundleIdentifier]) return;
    double version, w, h, orientation, scale, x, y, rs, rx, ry;
    if (!axs_opensplit_number(layout[@"version"], 1, 1, &version) ||
        !axs_opensplit_number(layout[@"sceneWidth"], 64, 4096, &w) ||
        !axs_opensplit_number(layout[@"sceneHeight"], 64, 4096, &h) ||
        !axs_opensplit_number(layout[@"orientation"], 1, 4, &orientation) || floor(orientation) != orientation ||
        !axs_opensplit_number(layout[@"scale"], 0.01, 3, &scale) ||
        !axs_opensplit_number(layout[@"centerX"], -4, 5, &x) ||
        !axs_opensplit_number(layout[@"centerY"], -4, 5, &y) ||
        !axs_opensplit_number(layout[@"restoreScale"], 0.01, 3, &rs) ||
        !axs_opensplit_number(layout[@"restoreCenterX"], -4, 5, &rx) ||
        !axs_opensplit_number(layout[@"restoreCenterY"], -4, 5, &ry)) return;
    id mini = layout[@"mini"];
    if (![mini isKindOfClass:NSNumber.class] || !isfinite([mini doubleValue]) ||
        ([mini doubleValue] != 0 && [mini doubleValue] != 1)) return;
    UIInterfaceOrientation targetOrientation = (UIInterfaceOrientation)orientation;
    if (w != h && UIInterfaceOrientationIsLandscape(targetOrientation) != (w > h)) return;
    CGRect area = [self axs_opensplit_effectiveBounds];
    BOOL resized = !CGSizeEqualToSize(self.sceneSize, CGSizeMake(w, h)) || self.sceneOrientation != targetOrientation;
    self.sceneSize = CGSizeMake(w, h);
    self.sceneOrientation = targetOrientation;
    self.mini = [mini boolValue];
    self.axs_opensplit_restoreScale = rs;
    self.axs_opensplit_restoreCenter = CGPointMake(area.origin.x + rx * area.size.width, area.origin.y + ry * area.size.height);
    [self axs_opensplit_setScale:scale center:CGPointMake(area.origin.x + x * area.size.width, area.origin.y + y * area.size.height)];
    [self axs_opensplit_clamp];
    if (resized) [self.delegate axs_opensplit_window:self requestsContentSize:self.sceneSize orientation:self.sceneOrientation];
    [self axs_opensplit_changed];
}
@end
