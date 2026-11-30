// Backend-only declarations. Provenance and deliberate limitations: docs/BACKEND.md.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

@protocol AxsOpenSplitNativeApplicationController <NSObject>
+ (id)sharedInstance;
- (id)applicationWithBundleIdentifier:(NSString *)identifier;
@end
@protocol AxsOpenSplitNativeApplication <NSObject>
- (id)mainScene;
- (NSString *)_baseSceneIdentifier;
- (NSString *)bundleIdentifier;
@end
@protocol AxsOpenSplitNativeLauncher <NSObject>
- (BOOL)launchApplicationWithIdentifier:(NSString *)identifier suspended:(BOOL)suspended;
- (id)_accessibilityFrontMostApplication;
@end
@protocol AxsOpenSplitNativeSceneManager <NSObject>
+ (id)sharedInstance;
- (id)sceneWithIdentifier:(NSString *)identifier;
@end
@protocol AxsOpenSplitNativeScene <NSObject>
- (id)clientProcess;
- (NSString *)identifier;
- (id)settings;
- (id)uiPresentationManager;
- (void)updateSettings:(id)settings withTransitionContext:(id)context completion:(void (^)(void))completion;
@end
@protocol AxsOpenSplitNativeSettings <NSObject, NSCopying, NSMutableCopying>
- (CGRect)frame;
- (void)setFrame:(CGRect)frame;
- (void)setForeground:(BOOL)foreground;
// Exact long long (q) getter/setter: FBSMutableSceneSettings.h in
// nst/iOS-Runtime-Headers, read directly by the parent; see docs/BACKEND.md.
- (long long)interfaceOrientation;
- (void)setInterfaceOrientation:(long long)orientation;
@end
@protocol AxsOpenSplitNativePresentationManager <NSObject>
- (id)createPresenterWithIdentifier:(NSString *)identifier;
@end
@protocol AxsOpenSplitNativePresenter <NSObject>
- (void)activate;
- (id)presentationView;
- (void)deactivate;
- (void)invalidate;
@end

// Compare ABI types, not merely respondsToSelector:. Type offsets are separated by
// NSMethodSignature. Object class names do not change the object-pointer ABI.
static inline const char *axs_opensplit_unqualifiedType(const char *type) {
    while (type && *type && strchr("rnNoORV", *type)) ++type;
    return type;
}
static inline BOOL axs_opensplit_sameType(const char *actual, const char *expected) {
    actual = axs_opensplit_unqualifiedType(actual);
    expected = axs_opensplit_unqualifiedType(expected);
    if (!actual || !expected) return NO;
    if (expected[0] == '@' && !expected[1]) return actual[0] == '@' && actual[1] != '?';
    return strcmp(actual, expected) == 0;
}
static inline BOOL axs_opensplit_signature(id target, SEL selector, const char *result,
                                          NSArray<NSString *> *arguments) {
    if (!target || ![target respondsToSelector:selector]) return NO;
    NSMethodSignature *signature = [target methodSignatureForSelector:selector];
    if (!signature || signature.numberOfArguments != arguments.count + 2 ||
        !axs_opensplit_sameType(signature.methodReturnType, result)) return NO;
    for (NSUInteger i = 0; i < arguments.count; ++i) {
        if (!axs_opensplit_sameType([signature getArgumentTypeAtIndex:i + 2], arguments[i].UTF8String)) return NO;
    }
    return YES;
}
