#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class AxsOpenSplitWindow;
@protocol AxsOpenSplitWindowDelegate <NSObject>
- (void)axs_opensplit_windowRequestsClose:(AxsOpenSplitWindow *)window;
- (void)axs_opensplit_windowRequestsFullscreen:(AxsOpenSplitWindow *)window;
- (void)axs_opensplit_windowRequestsFocus:(AxsOpenSplitWindow *)window;
- (void)axs_opensplit_window:(AxsOpenSplitWindow *)window requestsContentSize:(CGSize)size orientation:(UIInterfaceOrientation)orientation;
- (void)axs_opensplit_windowDidChangeLayout:(AxsOpenSplitWindow *)window;
@end

/// Main-thread-only native view container. The parent owns the UIWindow and session.
@interface AxsOpenSplitWindow : UIView
@property(nonatomic,weak) id<AxsOpenSplitWindowDelegate> delegate;
@property(nonatomic,copy,readonly) NSString *bundleIdentifier;
@property(nonatomic,readonly) CGSize sceneSize;
@property(nonatomic,readonly) UIInterfaceOrientation sceneOrientation;
@property(nonatomic,readonly,getter=isMini) BOOL mini;
- (instancetype)initWithBundleIdentifier:(NSString *)bundleIdentifier sceneSize:(CGSize)size;
- (void)axs_opensplit_attachPresentationView:(UIView *)view;
- (void)axs_opensplit_setTitle:(NSString *)title;
- (void)axs_opensplit_setFocused:(BOOL)focused;
/// Bounds in the superview's coordinates; include the parent's desired safe-area inset.
- (void)axs_opensplit_constrainToBounds:(CGRect)bounds;
/// Property-list-safe schema version 1; no preferences or disk access.
- (NSDictionary *)axs_opensplit_layoutRepresentation;
/// Invalid or mismatched representations are rejected atomically.
- (void)axs_opensplit_applyLayoutRepresentation:(NSDictionary *)layout;
@end
NS_ASSUME_NONNULL_END
