#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
FOUNDATION_EXPORT NSString * const AxsOpenSplitPreferenceDomain;
FOUNDATION_EXPORT NSString * const AxsOpenSplitPreferenceNotification;
FOUNDATION_EXPORT void axs_opensplit_reloadConfig(void);
// Unknown lock state or unavailable lock monitoring is locked (fail closed).
FOUNDATION_EXPORT BOOL axs_opensplit_isUILocked(void);
FOUNDATION_EXPORT BOOL axs_opensplit_enabled(void);
FOUNDATION_EXPORT BOOL axs_opensplit_singleWindow(void);
FOUNDATION_EXPORT BOOL axs_opensplit_persistLayout(void);
FOUNDATION_EXPORT CGFloat axs_opensplit_initialScale(void);
FOUNDATION_EXPORT NSUInteger axs_opensplit_windowLimit(void);
FOUNDATION_EXPORT BOOL axs_opensplit_longPressEnabled(void);
FOUNDATION_EXPORT NSTimeInterval axs_opensplit_longPressDuration(void);
NS_ASSUME_NONNULL_END
