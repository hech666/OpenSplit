#import "AxsOpenSplitManager.h"
#import "AxsOpenSplitConfig.h"
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <substrate.h>
#import <notify.h>
#import <dlfcn.h>

static NSString * const axs_opensplit_shortcutType = @"com.axs.opensplit.open";
static NSHashTable<UIView *> *axs_opensplit_iconViews;
static char axs_opensplit_gestureKey;
static char axs_opensplit_targetKey;
static id axs_opensplit_object(id object, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    if (!object || ![object respondsToSelector:sel]) return nil;
    NSMethodSignature *signature = [object methodSignatureForSelector:sel];
    if (signature.numberOfArguments != 2 || signature.methodReturnType[0] != '@') return nil;
    @try { return ((id(*)(id,SEL))objc_msgSend)(object, sel); }
    @catch (__unused NSException *exception) { return nil; }
}
static BOOL axs_opensplit_boolean(id object, NSString *name, BOOL fallback) {
    SEL sel = NSSelectorFromString(name);
    if (!object || ![object respondsToSelector:sel]) return fallback;
    NSMethodSignature *sig = [object methodSignatureForSelector:sel];
    if (sig.numberOfArguments != 2 || (sig.methodReturnType[0] != 'B' && sig.methodReturnType[0] != 'c')) return fallback;
    @try { return ((BOOL(*)(id,SEL))objc_msgSend)(object, sel); }
    @catch (__unused NSException *exception) { return fallback; }
}
static NSString *axs_opensplit_iconIdentifier(id view) {
    id icon = axs_opensplit_object(view, @"icon");
    id identifier = axs_opensplit_object(icon, @"applicationBundleID");
    return [identifier isKindOfClass:NSString.class] && [identifier length] ? identifier : nil;
}
static BOOL axs_opensplit_lockMonitoringReady;
BOOL axs_opensplit_isUILocked(void) {
    if (!axs_opensplit_lockMonitoringReady) return YES;
    id lock = axs_opensplit_object(NSClassFromString(@"SBLockScreenManager"), @"sharedInstance");
    return axs_opensplit_boolean(lock, @"isUILocked", YES); // Unknown lock state fails closed.
}
@interface AxsOpenSplitIconTarget : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic,weak) UIView *axs_opensplit_view;
- (void)axs_opensplit_longPress:(UILongPressGestureRecognizer *)gesture;
@end
@implementation AxsOpenSplitIconTarget
- (BOOL)gestureRecognizerShouldBegin:(__unused UIGestureRecognizer *)gesture {
    return axs_opensplit_enabled() && axs_opensplit_longPressEnabled() && !axs_opensplit_isUILocked() && !axs_opensplit_boolean(self.axs_opensplit_view, @"isEditing", NO) && axs_opensplit_iconIdentifier(self.axs_opensplit_view).length;
}
- (void)axs_opensplit_longPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan || ![self gestureRecognizerShouldBegin:gesture]) return;
    id icon = axs_opensplit_object(self.axs_opensplit_view, @"icon");
    NSString *title = axs_opensplit_object(icon, @"displayName");
    [[AxsOpenSplitManager axs_opensplit_sharedManager] axs_opensplit_openApplication:axs_opensplit_iconIdentifier(self.axs_opensplit_view) title:[title isKindOfClass:NSString.class] ? title : nil];
}
@end
static void axs_opensplit_updateGesture(UIView *view) {
    UILongPressGestureRecognizer *gesture = objc_getAssociatedObject(view, &axs_opensplit_gestureKey);
    BOOL needed = view.window && axs_opensplit_enabled() && axs_opensplit_longPressEnabled() && axs_opensplit_iconIdentifier(view).length;
    if (!needed) { if (gesture) [view removeGestureRecognizer:gesture]; objc_setAssociatedObject(view, &axs_opensplit_gestureKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); objc_setAssociatedObject(view, &axs_opensplit_targetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); return; }
    if (!gesture) {
        AxsOpenSplitIconTarget *target = [AxsOpenSplitIconTarget new]; target.axs_opensplit_view = view;
        gesture = [[UILongPressGestureRecognizer alloc] initWithTarget:target action:@selector(axs_opensplit_longPress:)];
        gesture.delegate = target; gesture.cancelsTouchesInView = YES;
        objc_setAssociatedObject(view, &axs_opensplit_targetKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view, &axs_opensplit_gestureKey, gesture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [view addGestureRecognizer:gesture];
    }
    gesture.minimumPressDuration = axs_opensplit_longPressDuration();
}
void axs_opensplit_refreshIconGestures(void) { for (UIView *view in axs_opensplit_iconViews.allObjects) axs_opensplit_updateGesture(view); }
static void (*axs_opensplit_originalDidMove)(id, SEL);
static void axs_opensplit_didMove(id self, SEL cmd) { axs_opensplit_originalDidMove(self, cmd); [axs_opensplit_iconViews addObject:self]; axs_opensplit_updateGesture(self); }
static id (*axs_opensplit_originalItems)(id, SEL);
static id axs_opensplit_items(id self, SEL cmd) {
    id original = axs_opensplit_originalItems(self, cmd);
    if (!axs_opensplit_enabled() || !axs_opensplit_iconIdentifier(self).length || (original && ![original isKindOfClass:NSArray.class])) return original;
    // Use SpringBoardServices' item, not UIKit's similarly named shortcut class.
    Class itemClass = NSClassFromString(@"SBSApplicationShortcutItem");
    if (!itemClass) return original;
    @try {
        id item = [itemClass new];
        if (![item respondsToSelector:@selector(setType:)] || ![item respondsToSelector:@selector(setLocalizedTitle:)]) return original;
        NSString *type = axs_opensplit_shortcutType, *title = @"自由分屏";
        ((void(*)(id,SEL,id))objc_msgSend)(item, @selector(setType:), type);
        ((void(*)(id,SEL,id))objc_msgSend)(item, @selector(setLocalizedTitle:), title);
        NSMutableArray *items = original ? [original mutableCopy] : [NSMutableArray array];
        for (id existing in items) if ([axs_opensplit_object(existing, @"type") isEqual:axs_opensplit_shortcutType]) return original;
        [items addObject:item]; return items;
    } @catch (__unused NSException *exception) { return original; }
}
static void (*axs_opensplit_originalActivate)(id,SEL,id,id,id);
static void (*axs_opensplit_originalClassActivate)(id,SEL,id,id,id);
static BOOL axs_opensplit_consumeShortcut(id item, id identifier, id iconView) {
    if (![axs_opensplit_object(item, @"type") isEqual:axs_opensplit_shortcutType]) return NO;
    if (!axs_opensplit_enabled() || axs_opensplit_isUILocked()) return YES;
    NSString *bundle = [identifier isKindOfClass:NSString.class] ? identifier : axs_opensplit_iconIdentifier(iconView);
    [[AxsOpenSplitManager axs_opensplit_sharedManager] axs_opensplit_openApplication:bundle title:nil]; return YES;
}
static void axs_opensplit_activate(id self, SEL cmd, id item, id identifier, id iconView) { if (!axs_opensplit_consumeShortcut(item,identifier,iconView)) axs_opensplit_originalActivate(self,cmd,item,identifier,iconView); }
static void axs_opensplit_classActivate(id self, SEL cmd, id item, id identifier, id iconView) { if (!axs_opensplit_consumeShortcut(item,identifier,iconView)) axs_opensplit_originalClassActivate(self,cmd,item,identifier,iconView); }
static BOOL axs_opensplit_hookSignature(Class cls, SEL sel, NSUInteger count, char returnType) {
    Method method = class_getInstanceMethod(cls, sel);
    if (!method || method_getNumberOfArguments(method) != count) return NO;
    char type[64] = {0}; method_getReturnType(method,type,sizeof(type));
    if (type[0] != returnType) return NO;
    for (unsigned int i=2;i<count;i++) { method_getArgumentType(method,i,type,sizeof(type)); if (type[0] != '@') return NO; }
    return YES;
}
static void axs_opensplit_notification(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    (void)center; (void)observer; (void)object; (void)userInfo;
    NSString *event = (__bridge NSString *)name;
    dispatch_async(dispatch_get_main_queue(), ^{
        AxsOpenSplitManager *manager = [AxsOpenSplitManager axs_opensplit_sharedManager];
        [manager axs_opensplit_setLocked:axs_opensplit_isUILocked()];
        if ([event isEqualToString:AxsOpenSplitPreferenceNotification]) { axs_opensplit_reloadConfig(); [manager axs_opensplit_configurationChanged]; axs_opensplit_refreshIconGestures(); }
        else if ([event isEqualToString:@"com.axs.opensplit.show-picker"]) [manager axs_opensplit_showPicker];
        else if ([event isEqualToString:@"com.axs.opensplit.close-all"]) [manager axs_opensplit_closeAll];
    });
}
static void axs_opensplit_install(void) {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    axs_opensplit_reloadConfig();
    axs_opensplit_iconViews = [NSHashTable weakObjectsHashTable];
    AxsOpenSplitManager *manager = [AxsOpenSplitManager axs_opensplit_sharedManager];
    [manager axs_opensplit_setLocked:axs_opensplit_isUILocked()];
    CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
    for (NSString *name in @[AxsOpenSplitPreferenceNotification, @"com.axs.opensplit.show-picker", @"com.axs.opensplit.close-all"]) CFNotificationCenterAddObserver(center, NULL, axs_opensplit_notification, (__bridge CFStringRef)name, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    static int axs_opensplit_lockToken;
    uint32_t lockStatus = notify_register_dispatch("com.apple.springboard.lockstate", &axs_opensplit_lockToken, dispatch_get_main_queue(), ^(__unused int token) { [manager axs_opensplit_setLocked:axs_opensplit_isUILocked()]; });
    axs_opensplit_lockMonitoringReady = lockStatus == NOTIFY_STATUS_OK;
    [manager axs_opensplit_setLocked:axs_opensplit_isUILocked()];
    if (!axs_opensplit_lockMonitoringReady) NSLog(@"[OpenSplit] lock monitoring unavailable; window presentation remains disabled.");
    Class iconClass = NSClassFromString(@"SBIconView");
    if (!iconClass) { NSLog(@"[OpenSplit] SBIconView unavailable; use Preferences app picker."); return; }
    // Scope inherited UIView override to SBIconView, never hook all UIViews.
    SEL move = @selector(didMoveToWindow);
    Method inherited = class_getInstanceMethod(iconClass, move);
    if (inherited) { class_addMethod(iconClass, move, method_getImplementation(inherited), method_getTypeEncoding(inherited)); MSHookMessageEx(iconClass, move, (IMP)axs_opensplit_didMove, (IMP *)&axs_opensplit_originalDidMove); }
    SEL activate = NSSelectorFromString(@"activateShortcut:withBundleIdentifier:forIconView:");
    BOOL instanceAction = axs_opensplit_hookSignature(iconClass, activate, 5, 'v');
    Class meta = object_getClass(iconClass);
    BOOL classAction = axs_opensplit_hookSignature(meta, activate, 5, 'v');
    if (instanceAction) MSHookMessageEx(iconClass, activate, (IMP)axs_opensplit_activate, (IMP *)&axs_opensplit_originalActivate);
    if (classAction) MSHookMessageEx(meta, activate, (IMP)axs_opensplit_classActivate, (IMP *)&axs_opensplit_originalClassActivate);
    SEL items = NSSelectorFromString(@"applicationShortcutItems");
    if ((instanceAction || classAction) && axs_opensplit_hookSignature(iconClass, items, 2, '@')) MSHookMessageEx(iconClass, items, (IMP)axs_opensplit_items, (IMP *)&axs_opensplit_originalItems);
    else NSLog(@"[OpenSplit] Native shortcut route unavailable; use picker or optional long press.");
}
__attribute__((constructor)) static void axs_opensplit_entry(void) { dispatch_async(dispatch_get_main_queue(), ^{ axs_opensplit_install(); }); }
