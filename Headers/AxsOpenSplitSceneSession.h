#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@interface AxsOpenSplitSceneSession : NSObject
@property(nonatomic,copy,readonly) NSString *bundleIdentifier;
@property(nonatomic,strong,readonly,nullable) UIView *presentationView;
@property(nonatomic,readonly) BOOL active;
- (instancetype)initWithBundleIdentifier:(NSString *)bundleIdentifier;
- (void)axs_opensplit_openWithSize:(CGSize)size completion:(void (^)(BOOL success, NSError * _Nullable error))completion;
- (BOOL)axs_opensplit_resizeToSize:(CGSize)size orientation:(UIInterfaceOrientation)orientation error:(NSError * _Nullable * _Nullable)error;
- (void)axs_opensplit_setFocused:(BOOL)focused;
- (void)axs_opensplit_close;
- (void)axs_opensplit_returnToFullscreenWithCompletion:(void (^)(BOOL success, NSError * _Nullable error))completion;
@end
NS_ASSUME_NONNULL_END
