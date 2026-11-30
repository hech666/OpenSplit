#import <UIKit/UIKit.h>
NS_ASSUME_NONNULL_BEGIN
@interface AxsOpenSplitManager : NSObject
+ (instancetype)axs_opensplit_sharedManager;
- (void)axs_opensplit_openApplication:(NSString *)identifier title:(nullable NSString *)title;
- (void)axs_opensplit_showPicker;
- (void)axs_opensplit_closeAll;
- (void)axs_opensplit_configurationChanged;
- (void)axs_opensplit_setLocked:(BOOL)locked;
@end
FOUNDATION_EXPORT void axs_opensplit_refreshIconGestures(void);
NS_ASSUME_NONNULL_END
