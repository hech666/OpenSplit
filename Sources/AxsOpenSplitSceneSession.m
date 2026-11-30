#import "AxsOpenSplitSceneSession.h"
#import "AxsOpenSplitSceneNative.h"
#import <signal.h>
#import <errno.h>
#import <limits.h>
#import <math.h>
#import <QuartzCore/QuartzCore.h>

static NSString *const AxsOpenSplitSceneErrorDomain = @"com.axs.opensplit.scene";
static NSString *const AxsOpenSplitSessionInvalidated = @"com.axs.opensplit.session-invalidated";
static NSError *axs_opensplit_error(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:AxsOpenSplitSceneErrorDomain code:code
                          userInfo:@{NSLocalizedDescriptionKey:message}];
}
static BOOL axs_opensplit_sizeValid(CGSize size) {
    return isfinite(size.width) && isfinite(size.height) &&
           size.width >= 64.0 && size.height >= 64.0 && size.width <= 8192.0 && size.height <= 8192.0;
}
static BOOL axs_opensplit_frameMatches(id<AxsOpenSplitNativeScene> scene, CGSize size, long long orientation) {
    @try {
        id settings = [scene settings];
        if (!axs_opensplit_signature(settings, @selector(frame), @encode(CGRect), @[]) ||
            !axs_opensplit_signature(settings, @selector(interfaceOrientation), @encode(long long), @[]) ||
            [(id<AxsOpenSplitNativeSettings>)settings interfaceOrientation] != orientation) return NO;
        CGRect frame = [(id<AxsOpenSplitNativeSettings>)settings frame];
        return isfinite(frame.origin.x) && isfinite(frame.origin.y) &&
               fabs(frame.origin.x) < 0.5 && fabs(frame.origin.y) < 0.5 &&
               fabs(frame.size.width - size.width) < 0.5 && fabs(frame.size.height - size.height) < 0.5;
    } @catch (__unused NSException *exception) { return NO; }
}
static NSMutableSet<NSString *> *axs_opensplit_restoreQuarantine(void) {
    static NSMutableSet *identifiers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ identifiers = [NSMutableSet set]; });
    return identifiers;
}
static NSMutableDictionary<NSString *, NSMutableSet<NSString *> *> *axs_opensplit_pendingUpdates(void) {
    static NSMutableDictionary *updates;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ updates = [NSMutableDictionary dictionary]; });
    return updates;
}
static NSMutableSet<NSString *> *axs_opensplit_restoreAcknowledged(void) {
    static NSMutableSet *identifiers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ identifiers = [NSMutableSet set]; });
    return identifiers;
}
static NSString *axs_opensplit_beginUpdate(NSString *identifier) {
    NSString *token = NSUUID.UUID.UUIDString;
    NSMutableSet *tokens = axs_opensplit_pendingUpdates()[identifier];
    if (!tokens) axs_opensplit_pendingUpdates()[identifier] = tokens = [NSMutableSet set];
    [tokens addObject:token];
    return token;
}
static void axs_opensplit_clearRestoredQuarantine(NSString *identifier) {
    if ([axs_opensplit_restoreAcknowledged() containsObject:identifier] && !axs_opensplit_pendingUpdates()[identifier].count) {
        [axs_opensplit_restoreQuarantine() removeObject:identifier];
        [axs_opensplit_restoreAcknowledged() removeObject:identifier];
    }
}
static void axs_opensplit_endUpdate(NSString *identifier, NSString *token) {
    NSMutableSet *tokens = axs_opensplit_pendingUpdates()[identifier];
    [tokens removeObject:token];
    if (!tokens.count) [axs_opensplit_pendingUpdates() removeObjectForKey:identifier];
    axs_opensplit_clearRestoredQuarantine(identifier);
}
static void axs_opensplit_requireMain(void) {
    if (!NSThread.isMainThread) {
        [NSException raise:NSInternalInconsistencyException format:@"OpenSplit scene operations require the main thread"];
    }
}
static NSMapTable<NSString *, AxsOpenSplitSceneSession *> *axs_opensplit_owners(void) {
    static NSMapTable *owners;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ owners = [NSMapTable strongToWeakObjectsMapTable]; });
    return owners;
}
// FBProcess.pid is NSInteger in Theos, int in the recovered iOS16 process
// surface. NSInvocation reads the actual checked encoding, never a guessed cast.
static pid_t axs_opensplit_processID(id process) {
    SEL selector = NSSelectorFromString(@"pid");
    if (![process respondsToSelector:selector]) return 0;
    NSMethodSignature *signature = [process methodSignatureForSelector:selector];
    if (!signature || signature.numberOfArguments != 2) return 0;
    const char *type = axs_opensplit_unqualifiedType(signature.methodReturnType);
    if (strcmp(type, @encode(int)) && strcmp(type, @encode(NSInteger))) return 0;
    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    invocation.target = process;
    invocation.selector = selector;
    [invocation invoke];
    long long value = 0;
    if (signature.methodReturnLength == sizeof(int)) {
        int temporary = 0; [invocation getReturnValue:&temporary]; value = temporary;
    } else if (signature.methodReturnLength == sizeof(NSInteger)) {
        NSInteger temporary = 0; [invocation getReturnValue:&temporary]; value = temporary;
    }
    return value > 0 && value <= INT_MAX ? (pid_t)value : 0;
}

static id<AxsOpenSplitNativeSceneManager> axs_opensplit_nativeSceneManager(void) {
    id cls = NSClassFromString(@"FBSceneManager");
    return axs_opensplit_signature(cls, @selector(sharedInstance), "@", @[]) ? [cls sharedInstance] : nil;
}
// After acquisition, use only the captured REAL identifier. Do not rediscover a
// default scene during health/restore: another window may become the default.
static id axs_opensplit_registeredScene(NSString *identifier) {
    if (![identifier isKindOfClass:NSString.class] || !identifier.length) return nil;
    id<AxsOpenSplitNativeSceneManager> manager = axs_opensplit_nativeSceneManager();
    return axs_opensplit_signature(manager, @selector(sceneWithIdentifier:), "@", @[@"@"]) ?
        [manager sceneWithIdentifier:identifier] : nil;
}
static BOOL axs_opensplit_usableScene(id<AxsOpenSplitNativeScene> scene, NSString *bundle,
                                     NSString *expectedIdentifier, NSString **reason) {
    *reason = @"scene=nil";
    if (!scene) return NO;
    if (!axs_opensplit_signature(scene, @selector(identifier), "@", @[]) ||
        !axs_opensplit_signature(scene, @selector(clientProcess), "@", @[])) {
        *reason = @"scene_getter_ABI"; return NO;
    }
    id identifier = [scene identifier];
    if (![identifier isKindOfClass:NSString.class] || ![identifier length] ||
        (expectedIdentifier && ![identifier isEqualToString:expectedIdentifier])) {
        *reason = @"scene_identifier_mismatch"; return NO;
    }
    if (axs_opensplit_registeredScene(identifier) != scene) {
        *reason = @"scene_not_registered"; return NO;
    }
    id process = [scene clientProcess];
    if (!axs_opensplit_signature(process, @selector(bundleIdentifier), "@", @[]) ||
        ![[(id<AxsOpenSplitNativeApplication>)process bundleIdentifier] isEqual:bundle]) {
        *reason = process ? @"process_bundle_mismatch_or_ABI" : @"process=nil"; return NO;
    }
    pid_t pid = axs_opensplit_processID(process);
    if (pid <= 0) {
        NSMethodSignature *sig = [process methodSignatureForSelector:NSSelectorFromString(@"pid")];
        *reason = [NSString stringWithFormat:@"pid_unusable(type=%s)", sig ? sig.methodReturnType : "missing"];
        return NO;
    }
    if (kill(pid, 0) == -1 && errno == ESRCH) { *reason = @"process_exited"; return NO; }
    *reason = @"live";
    return YES;
}
static id axs_opensplit_primaryHandleScene(id application, NSString *bundle,
                                           NSMutableDictionary *diagnostics, BOOL *supported) {
    id factory = NSClassFromString(@"SBDeviceApplicationSceneEntity");
    if (!axs_opensplit_signature(factory, @selector(defaultEntityWithApplicationForMainDisplay:), "@", @[@"@"])) {
        diagnostics[@"entity"] = @"factory_unavailable_or_ABI"; return nil;
    }
    *supported = YES;
    id<AxsOpenSplitNativeSceneEntity> entity = [factory defaultEntityWithApplicationForMainDisplay:application];
    diagnostics[@"entity"] = entity ? @"resolved" : @"nil";
    if (!entity) return nil;
    if (!axs_opensplit_signature(entity, @selector(sceneHandle), "@", @[])) {
        diagnostics[@"handle"] = @"getter_ABI"; return nil;
    }
    id<AxsOpenSplitNativeSceneHandle> handle = [entity sceneHandle];
    if (!handle) { diagnostics[@"handle"] = @"nil"; return nil; }
    if (!axs_opensplit_signature(handle, @selector(sceneIdentifier), "@", @[]) ||
        !axs_opensplit_signature(handle, @selector(sceneIfExists), "@", @[])) {
        diagnostics[@"handle"] = @"scene_getter_ABI"; return nil;
    }
    id identifier = [handle sceneIdentifier];
    if (![identifier isKindOfClass:NSString.class] || ![identifier length]) {
        diagnostics[@"handle"] = @"identifier_missing"; return nil;
    }
    id scene = [handle sceneIfExists];
    NSString *reason = nil;
    BOOL usable = axs_opensplit_usableScene(scene, bundle, identifier, &reason);
    diagnostics[@"handle"] = reason;
    return usable ? scene : nil;
}
static NSString *axs_opensplit_discoverySummary(NSDictionary *diagnostics) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *key in @[@"entity", @"handle", @"base", @"legacy", @"enumeration", @"exception"])
        if (diagnostics[key]) [parts addObject:[NSString stringWithFormat:@"%@=%@", key, diagnostics[key]]];
    return [parts componentsJoinedByString:@"; "];
}

@interface AxsOpenSplitSceneSession () {
    NSString *_axs_opensplit_bundle;
    NSString *_axs_opensplit_sceneID;
    id<AxsOpenSplitNativeApplication> _axs_opensplit_application;
    id<AxsOpenSplitNativeScene> _axs_opensplit_scene;
    id _axs_opensplit_savedSettings;
    id _axs_opensplit_presentationManager;
    id<AxsOpenSplitNativePresenter> _axs_opensplit_presenter;
    UIView *_axs_opensplit_view;
    NSTimer *_axs_opensplit_timer;
    void (^_axs_opensplit_openCompletion)(BOOL, NSError *);
    NSUInteger _axs_opensplit_generation;
    BOOL _axs_opensplit_active;
    BOOL _axs_opensplit_opening;
    BOOL _axs_opensplit_restoring;
    BOOL _axs_opensplit_changedSettings;
    BOOL _axs_opensplit_focusWarning;
    pid_t _axs_opensplit_pid;
    CGSize _axs_opensplit_size;
    NSMutableDictionary *_axs_opensplit_discoveryDiagnostics;
}
+ (id<AxsOpenSplitNativeScene>)axs_opensplit_discoverSceneForApplication:(id<AxsOpenSplitNativeApplication>)application diagnostics:(NSMutableDictionary * _Nullable)diagnostics error:(NSError * _Nullable * _Nullable)error;
- (void)axs_opensplit_finishOpen:(NSError * _Nullable)error;
- (void)axs_opensplit_pollForScene:(NSUInteger)generation deadline:(CFTimeInterval)deadline;
- (void)axs_opensplit_attachScene:(id<AxsOpenSplitNativeScene>)scene generation:(NSUInteger)generation;
- (BOOL)axs_opensplit_healthy;
- (void)axs_opensplit_invalidateUnexpectedly:(NSError *)error;
- (void)axs_opensplit_releaseWithCompletion:(void (^)(NSError * _Nullable))completion;
- (void)axs_opensplit_verifyFullscreen:(NSUInteger)generation deadline:(CFTimeInterval)deadline completion:(void (^)(BOOL, NSError * _Nullable))completion;
@end

@implementation AxsOpenSplitSceneSession
- (instancetype)initWithBundleIdentifier:(NSString *)bundleIdentifier {
    if ((self = [super init])) _axs_opensplit_bundle = [bundleIdentifier copy];
    return self;
}
- (NSString *)bundleIdentifier { return _axs_opensplit_bundle; }
- (UIView *)presentationView { return _axs_opensplit_view; }
- (BOOL)active {
    if (NSThread.isMainThread && _axs_opensplit_active && ![self axs_opensplit_healthy]) {
        [self axs_opensplit_invalidateUnexpectedly:axs_opensplit_error(15, @"Native scene or presenter is no longer live.")];
    }
    return _axs_opensplit_active;
}
- (void)axs_opensplit_finishOpen:(NSError *)error {
    void (^completion)(BOOL, NSError *) = _axs_opensplit_openCompletion;
    _axs_opensplit_openCompletion = nil;
    _axs_opensplit_opening = NO;
    if (!completion) return;
    if (error) {
        [self axs_opensplit_releaseWithCompletion:^(NSError *restoreError) {
            completion(NO, restoreError ?: error);
        }];
    } else completion(YES, nil);
}
- (void)axs_opensplit_openWithSize:(CGSize)size completion:(void (^)(BOOL, NSError *))completion {
    axs_opensplit_requireMain();
    if (!completion) return;
    if (_axs_opensplit_opening || _axs_opensplit_active || _axs_opensplit_restoring) {
        completion(NO, axs_opensplit_error(1, @"Session is already open, opening, or restoring.")); return;
    }
    if (!_axs_opensplit_bundle.length || [_axs_opensplit_bundle isEqualToString:@"com.apple.springboard"] || !axs_opensplit_sizeValid(size)) {
        completion(NO, axs_opensplit_error(2, @"Invalid application identifier or logical scene size.")); return;
    }
    _axs_opensplit_openCompletion = [completion copy];
    _axs_opensplit_discoveryDiagnostics = [NSMutableDictionary dictionary];
    _axs_opensplit_opening = YES;
    _axs_opensplit_size = size;
    NSUInteger generation = ++_axs_opensplit_generation;
    @try {
        id controllerClass = NSClassFromString(@"SBApplicationController");
        if (!axs_opensplit_signature(controllerClass, @selector(sharedInstance), "@", @[])) {
            [self axs_opensplit_finishOpen:axs_opensplit_error(3, @"SBApplicationController.sharedInstance is unavailable or has an incompatible signature.")]; return;
        }
        id<AxsOpenSplitNativeApplicationController> controller = [controllerClass sharedInstance];
        if (!axs_opensplit_signature(controller, @selector(applicationWithBundleIdentifier:), "@", @[@"@"])) {
            [self axs_opensplit_finishOpen:axs_opensplit_error(3, @"Application lookup is unavailable or incompatible.")]; return;
        }
        _axs_opensplit_application = [controller applicationWithBundleIdentifier:_axs_opensplit_bundle];
        if (!axs_opensplit_signature(_axs_opensplit_application, @selector(bundleIdentifier), "@", @[]) ||
            ![[_axs_opensplit_application bundleIdentifier] isEqualToString:_axs_opensplit_bundle]) {
            [self axs_opensplit_finishOpen:axs_opensplit_error(4, @"Requested application could not be resolved with a matching bundle identity.")]; return;
        }
        NSError *discoveryError = nil;
        id<AxsOpenSplitNativeScene> existing = [AxsOpenSplitSceneSession axs_opensplit_discoverSceneForApplication:_axs_opensplit_application diagnostics:_axs_opensplit_discoveryDiagnostics error:&discoveryError];
        if (discoveryError) { [self axs_opensplit_finishOpen:discoveryError]; return; }
        id existingProcess = axs_opensplit_signature(existing, @selector(clientProcess), "@", @[]) ? [existing clientProcess] : nil;
        pid_t existingPID = axs_opensplit_processID(existingProcess);
        if (!existing || existingPID <= 0 || (kill(existingPID, 0) == -1 && errno == ESRCH)) {
            id<AxsOpenSplitNativeLauncher> launcher = (id)UIApplication.sharedApplication;
            if (!axs_opensplit_signature(launcher, @selector(launchApplicationWithIdentifier:suspended:), @encode(BOOL), @[@"@", @(@encode(BOOL))])) {
                [self axs_opensplit_finishOpen:axs_opensplit_error(5, @"Native SpringBoard launcher is unavailable or incompatible.")]; return;
            }
            if (![launcher launchApplicationWithIdentifier:_axs_opensplit_bundle suspended:NO]) {
                [self axs_opensplit_finishOpen:axs_opensplit_error(6, @"SpringBoard rejected the application launch request.")]; return;
            }
        }
        [self axs_opensplit_pollForScene:generation deadline:CACurrentMediaTime() + 8.0];
    } @catch (NSException *exception) {
        [self axs_opensplit_finishOpen:axs_opensplit_error(7, exception.reason ?: @"Native discovery exception.")];
    }
}
+ (id<AxsOpenSplitNativeScene>)axs_opensplit_discoverSceneForApplication:(id<AxsOpenSplitNativeApplication>)application diagnostics:(NSMutableDictionary *)diagnostics error:(NSError **)error {
    if (error) *error = nil;
    diagnostics = diagnostics ?: [NSMutableDictionary dictionary];
    [diagnostics removeAllObjects];
    BOOL supported = NO;
    NSString *bundle = axs_opensplit_signature(application, @selector(bundleIdentifier), "@", @[]) ? [application bundleIdentifier] : nil;
    if (![bundle isKindOfClass:NSString.class] || !bundle.length) {
        if (error) *error = axs_opensplit_error(4, @"Cannot discover a scene without a verified application identity.");
        return nil;
    }
    // The original's main-display ENTITY -> HANDLE -> sceneIfExists path.
    // A base identifier is only a candidate; it need not name a registered scene.
    @try {
        id scene = axs_opensplit_primaryHandleScene(application, bundle, diagnostics, &supported);
        if (scene) return scene;
    } @catch (NSException *exception) { diagnostics[@"exception"] = [@"entity:" stringByAppendingString:exception.name]; }
    @try {
        if (axs_opensplit_signature(application, @selector(_baseSceneIdentifier), "@", @[])) {
            supported = YES;
            id identifier = [application _baseSceneIdentifier];
            id scene = [identifier isKindOfClass:NSString.class] ? axs_opensplit_registeredScene(identifier) : nil;
            NSString *reason = nil;
            BOOL usable = axs_opensplit_usableScene(scene, bundle, identifier, &reason);
            diagnostics[@"base"] = reason;
            if (usable) return scene;
        } else diagnostics[@"base"] = @"unavailable_or_ABI";
        if (axs_opensplit_signature(application, @selector(mainScene), "@", @[])) {
            supported = YES;
            id scene = [application mainScene];
            NSString *reason = nil;
            BOOL usable = axs_opensplit_usableScene(scene, bundle, nil, &reason);
            diagnostics[@"legacy"] = reason;
            if (usable) return scene;
        } else diagnostics[@"legacy"] = @"unavailable_or_ABI";
        id<AxsOpenSplitNativeSceneManager> manager = axs_opensplit_nativeSceneManager();
        if (axs_opensplit_signature(manager, @selector(scenesMatchingPredicate:), "@", @[@"@"])) {
            supported = YES;
            id collection = [manager scenesMatchingPredicate:[NSPredicate predicateWithValue:YES]];
            NSArray *scenes = [collection isKindOfClass:NSArray.class] ? collection :
                [collection isKindOfClass:NSSet.class] ? [collection allObjects] :
                [collection isKindOfClass:NSOrderedSet.class] ? [collection array] : nil;
            if (!scenes || scenes.count > 4096) diagnostics[@"enumeration"] = @"invalid_collection";
            else {
                Class specClass = NSClassFromString(@"UIApplicationSceneSpecification");
                NSMutableArray *matches = [NSMutableArray array];
                for (id<AxsOpenSplitNativeScene> scene in scenes) {
                    // Do not select an arbitrary extension/keyboard scene, or the
                    // first of multiple app windows. No private block ABI is used.
                    if (!specClass || !axs_opensplit_signature(scene, @selector(specification), "@", @[]) ||
                        ![[scene specification] isKindOfClass:specClass]) continue;
                    NSString *reason = nil;
                    if (axs_opensplit_usableScene(scene, bundle, nil, &reason) && ![matches containsObject:scene]) [matches addObject:scene];
                    if (matches.count > 1) break;
                }
                diagnostics[@"enumeration"] = [NSString stringWithFormat:@"live_matches=%lu", (unsigned long)matches.count];
                if (matches.count == 1) return matches.firstObject;
                if (matches.count > 1 && error) *error = axs_opensplit_error(26, @"Multiple live app scenes were found, but no verified primary handle selected one. Refusing an arbitrary scene.");
            }
        } else diagnostics[@"enumeration"] = @"unavailable_or_ABI";
    } @catch (NSException *exception) { diagnostics[@"exception"] = exception.name; }
    if (!supported && error) *error = axs_opensplit_error(4, [@"No compatible scene-discovery route. " stringByAppendingString:axs_opensplit_discoverySummary(diagnostics)]);
    return nil;
}
- (void)axs_opensplit_pollForScene:(NSUInteger)generation deadline:(CFTimeInterval)deadline {
    if (generation != _axs_opensplit_generation || !_axs_opensplit_opening) return;
    @try {
        NSError *discoveryError = nil;
        id<AxsOpenSplitNativeScene> scene = [AxsOpenSplitSceneSession axs_opensplit_discoverSceneForApplication:_axs_opensplit_application diagnostics:_axs_opensplit_discoveryDiagnostics error:&discoveryError];
        if (discoveryError) { [self axs_opensplit_finishOpen:discoveryError]; return; }
        if (scene) {
            if (!axs_opensplit_signature(scene, @selector(clientProcess), "@", @[])) {
                [self axs_opensplit_finishOpen:axs_opensplit_error(9, @"Located scene has no compatible client-process getter.")]; return;
            }
            pid_t candidatePID = axs_opensplit_processID([scene clientProcess]);
            if (candidatePID > 0 && !(kill(candidatePID, 0) == -1 && errno == ESRCH)) {
                [self axs_opensplit_attachScene:scene generation:generation]; return;
            }
        }
        if (CACurrentMediaTime() >= deadline) {
            NSString *details = axs_opensplit_discoverySummary(_axs_opensplit_discoveryDiagnostics);
            NSString *message = [NSString stringWithFormat:@"未取得可托管的活跃 App 场景（等待 8 秒）。\n%@\n请截图反馈以上诊断；本次没有创建浮窗。", details];
            [self axs_opensplit_finishOpen:axs_opensplit_error(8, message)]; return;
        }
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf axs_opensplit_pollForScene:generation deadline:deadline];
        });
    } @catch (NSException *exception) {
        [self axs_opensplit_finishOpen:axs_opensplit_error(7, exception.reason ?: @"Scene lookup exception.")];
    }
}
- (void)axs_opensplit_attachScene:(id<AxsOpenSplitNativeScene>)scene generation:(NSUInteger)generation {
    @try {
        if (generation != _axs_opensplit_generation || !_axs_opensplit_opening) return;
        for (NSString *name in @[@"identifier", @"clientProcess", @"settings", @"uiPresentationManager"]) {
            if (!axs_opensplit_signature(scene, NSSelectorFromString(name), "@", @[])) {
                [self axs_opensplit_finishOpen:axs_opensplit_error(9, [@"Missing/incompatible FBScene API: " stringByAppendingString:name])]; return;
            }
        }
        if (!axs_opensplit_signature(scene, @selector(updateSettings:withTransitionContext:completion:), "v", @[@"@", @"@", @"@?"])) {
            [self axs_opensplit_finishOpen:axs_opensplit_error(9, @"Scene settings transaction signature is unavailable.")]; return;
        }
        NSString *sceneID = [scene identifier];
        id process = [scene clientProcess];
        if (![sceneID isKindOfClass:NSString.class] || !sceneID.length ||
            !axs_opensplit_signature(process, @selector(bundleIdentifier), "@", @[]) ||
            ![[(id<AxsOpenSplitNativeApplication>)process bundleIdentifier] isEqualToString:_axs_opensplit_bundle] ||
            !(axs_opensplit_processID(process) > 0)) {
            [self axs_opensplit_finishOpen:axs_opensplit_error(10, @"Scene has no verified live process matching the requested bundle.")]; return;
        }
        if ([axs_opensplit_restoreQuarantine() containsObject:sceneID]) {
            [self axs_opensplit_finishOpen:axs_opensplit_error(24, @"An earlier settings restoration is still unacknowledged for this scene. Reuse is blocked to prevent late settings races.")]; return;
        }
        AxsOpenSplitSceneSession *owner = [axs_opensplit_owners() objectForKey:sceneID];
        if (owner && owner != self) {
            [self axs_opensplit_finishOpen:axs_opensplit_error(11, @"Another OpenSplit session owns this scene.")]; return;
        }
        id settings = [scene settings];
        id<AxsOpenSplitNativeSettings> mutableSettings = [settings mutableCopy];
        if (!mutableSettings || !axs_opensplit_signature(mutableSettings, @selector(setFrame:), "v", @[@(@encode(CGRect))]) ||
            !axs_opensplit_signature(mutableSettings, @selector(setForeground:), "v", @[@(@encode(BOOL))]) ||
            !axs_opensplit_signature(mutableSettings, @selector(setInterfaceOrientation:), "v", @[@(@encode(long long))])) {
            [self axs_opensplit_finishOpen:axs_opensplit_error(9, @"Mutable frame/foreground scene settings are unavailable.")]; return;
        }
        _axs_opensplit_scene = scene;
        _axs_opensplit_sceneID = [sceneID copy];
        _axs_opensplit_savedSettings = [settings copy];
        _axs_opensplit_pid = axs_opensplit_processID(process);
        [axs_opensplit_owners() setObject:self forKey:sceneID];
        if (!_axs_opensplit_savedSettings) {
            [self axs_opensplit_finishOpen:axs_opensplit_error(9, @"Unable to capture settings for restoration.")]; return;
        }
        id<AxsOpenSplitNativePresentationManager> manager = [scene uiPresentationManager];
        if (!axs_opensplit_signature(manager, @selector(createPresenterWithIdentifier:), "@", @[@"@"])) {
            [self axs_opensplit_finishOpen:axs_opensplit_error(12, @"Native UI presentation manager is unavailable.")]; return;
        }
        _axs_opensplit_presentationManager = manager;
        NSString *identifier = [@"com.axs.opensplit.presenter." stringByAppendingString:NSUUID.UUID.UUIDString];
        _axs_opensplit_presenter = [manager createPresenterWithIdentifier:identifier];
        for (NSString *name in @[@"activate", @"deactivate", @"invalidate"]) {
            if (!axs_opensplit_signature(_axs_opensplit_presenter, NSSelectorFromString(name), "v", @[])) {
                [self axs_opensplit_finishOpen:axs_opensplit_error(12, [@"Missing/incompatible presenter lifecycle: " stringByAppendingString:name])]; return;
            }
        }
        if (!axs_opensplit_signature(_axs_opensplit_presenter, @selector(presentationView), "@", @[])) {
            [self axs_opensplit_finishOpen:axs_opensplit_error(12, @"Native presenter cannot provide a presentation view.")]; return;
        }
        [_axs_opensplit_presenter activate];
        id nativeView = [_axs_opensplit_presenter presentationView];
        if (![nativeView isKindOfClass:UIView.class]) {
            [self axs_opensplit_finishOpen:axs_opensplit_error(12, @"Presenter did not return a native UIView; no empty fallback is used.")]; return;
        }
        _axs_opensplit_view = nativeView;
        [mutableSettings setFrame:(CGRect){CGPointZero, _axs_opensplit_size}];
        [mutableSettings setForeground:YES];
        [mutableSettings setInterfaceOrientation:(long long)UIInterfaceOrientationPortrait];
        _axs_opensplit_changedSettings = YES;
        NSString *updateIdentifier = [_axs_opensplit_sceneID copy];
        NSString *updateToken = axs_opensplit_beginUpdate(updateIdentifier);
        __weak typeof(self) weakSelf = self;
        [scene updateSettings:mutableSettings withTransitionContext:nil completion:^{
            dispatch_async(dispatch_get_main_queue(), ^{
                axs_opensplit_endUpdate(updateIdentifier, updateToken);
                typeof(self) self = weakSelf;
                if (!self || self->_axs_opensplit_generation != generation || !self->_axs_opensplit_opening) return;
                if (![self axs_opensplit_healthy]) {
                    [self axs_opensplit_finishOpen:axs_opensplit_error(13, @"Scene/presenter invalidated during settings application.")]; return;
                }
                if (!axs_opensplit_frameMatches(self->_axs_opensplit_scene, self->_axs_opensplit_size, UIInterfaceOrientationPortrait)) {
                    [self axs_opensplit_finishOpen:axs_opensplit_error(25, @"Native scene settings acknowledged but did not expose the requested frame.")]; return;
                }
                self->_axs_opensplit_view.frame = (CGRect){CGPointZero, self->_axs_opensplit_size};
                self->_axs_opensplit_active = YES;
                self->_axs_opensplit_timer = [NSTimer timerWithTimeInterval:0.75 repeats:YES block:^(NSTimer *timer) {
                    typeof(self) live = weakSelf;
                    if (!live) { [timer invalidate]; return; }
                    if (![live axs_opensplit_healthy]) [live axs_opensplit_invalidateUnexpectedly:axs_opensplit_error(15, @"Scene process or native presenter disappeared.")];
                }];
                [NSRunLoop.mainRunLoop addTimer:self->_axs_opensplit_timer forMode:NSRunLoopCommonModes];
                [self axs_opensplit_finishOpen:nil];
            });
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            typeof(self) self = weakSelf;
            if (self && self->_axs_opensplit_generation == generation && self->_axs_opensplit_opening)
                [self axs_opensplit_finishOpen:axs_opensplit_error(14, @"Scene settings completion timed out.")];
        });
    } @catch (NSException *exception) {
        [self axs_opensplit_finishOpen:axs_opensplit_error(7, exception.reason ?: @"Native presentation exception.")];
    }
}
- (BOOL)axs_opensplit_healthy {
    @try {
        if (!_axs_opensplit_scene || !_axs_opensplit_presenter || !_axs_opensplit_view ||
            [axs_opensplit_owners() objectForKey:_axs_opensplit_sceneID] != self ||
            axs_opensplit_registeredScene(_axs_opensplit_sceneID) != _axs_opensplit_scene ||
            !axs_opensplit_signature(_axs_opensplit_scene, @selector(clientProcess), "@", @[]) ||
            !axs_opensplit_signature(_axs_opensplit_presenter, @selector(presentationView), "@", @[]) ||
            [_axs_opensplit_presenter presentationView] != _axs_opensplit_view) return NO;
        id process = [_axs_opensplit_scene clientProcess];
        if (!axs_opensplit_signature(process, @selector(bundleIdentifier), "@", @[]) ||
            axs_opensplit_processID(process) != _axs_opensplit_pid ||
            ![[(id<AxsOpenSplitNativeApplication>)process bundleIdentifier] isEqualToString:_axs_opensplit_bundle]) return NO;
        if (kill(_axs_opensplit_pid, 0) == -1 && errno == ESRCH) return NO;
        return YES;
    } @catch (__unused NSException *exception) { return NO; }
}
- (void)axs_opensplit_invalidateUnexpectedly:(NSError *)error {
    axs_opensplit_requireMain();
    if (!_axs_opensplit_active && !_axs_opensplit_opening) return;
    [self axs_opensplit_close];
    // Local notification, object is exactly the session retained by the manager.
    // This is a real polling result, NOT an invented private OS notification.
    [NSNotificationCenter.defaultCenter postNotificationName:AxsOpenSplitSessionInvalidated
                                                      object:self userInfo:@{@"error":error}];
}
- (BOOL)axs_opensplit_resizeToSize:(CGSize)size orientation:(UIInterfaceOrientation)orientation error:(NSError **)error {
    axs_opensplit_requireMain();
    if (error) *error = nil;
    if (!_axs_opensplit_active || ![self axs_opensplit_healthy]) {
        NSError *failure = axs_opensplit_error(15, @"Cannot resize an inactive or invalid native scene.");
        if (error) *error = failure;
        if (_axs_opensplit_active) [self axs_opensplit_invalidateUnexpectedly:failure];
        return NO;
    }
    BOOL validOrientation = orientation == UIInterfaceOrientationPortrait || orientation == UIInterfaceOrientationPortraitUpsideDown ||
                            orientation == UIInterfaceOrientationLandscapeLeft || orientation == UIInterfaceOrientationLandscapeRight;
    if (!axs_opensplit_sizeValid(size) || !validOrientation) {
        if (error) *error = axs_opensplit_error(16, @"Invalid scene size or unsupported interface orientation value.");
        return NO;
    }
    BOOL submitted = NO;
    @try {
        id<AxsOpenSplitNativeSettings> settings = [[_axs_opensplit_scene settings] mutableCopy];
        if (!axs_opensplit_signature(settings, @selector(setFrame:), "v", @[@(@encode(CGRect))]) ||
            !axs_opensplit_signature(settings, @selector(setInterfaceOrientation:), "v", @[@(@encode(long long))])) {
            if (error) *error = axs_opensplit_error(9, @"Frame or long-long interface-orientation setter is unavailable/incompatible."); return NO;
        }
        [settings setFrame:(CGRect){CGPointZero, size}];
        [settings setInterfaceOrientation:(long long)orientation];
        NSUInteger generation = ++_axs_opensplit_generation;
        _axs_opensplit_size = size;
        NSString *updateIdentifier = [_axs_opensplit_sceneID copy];
        NSString *updateToken = axs_opensplit_beginUpdate(updateIdentifier);
        __weak typeof(self) weakSelf = self;
        __block BOOL replied = NO;
        submitted = YES;
        [_axs_opensplit_scene updateSettings:settings withTransitionContext:nil completion:^{
            dispatch_async(dispatch_get_main_queue(), ^{
                axs_opensplit_endUpdate(updateIdentifier, updateToken);
                replied = YES;
                typeof(self) self = weakSelf;
                if (!self || !self->_axs_opensplit_active || self->_axs_opensplit_generation != generation) return;
                if (![self axs_opensplit_healthy]) {
                    [self axs_opensplit_invalidateUnexpectedly:axs_opensplit_error(15, @"Scene invalidated while resizing.")]; return;
                }
                if (!axs_opensplit_frameMatches(self->_axs_opensplit_scene, size, orientation)) {
                    [self axs_opensplit_invalidateUnexpectedly:axs_opensplit_error(25, @"Native scene did not expose the acknowledged resize frame.")]; return;
                }
                self->_axs_opensplit_view.frame = (CGRect){CGPointZero, size};
                [NSNotificationCenter.defaultCenter postNotificationName:@"com.axs.opensplit.session-layout-confirmed"
                                                                  object:self userInfo:@{@"width":@(size.width), @"height":@(size.height), @"orientation":@(orientation)}];
            });
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            typeof(self) self = weakSelf;
            if (!replied && self && self->_axs_opensplit_active && self->_axs_opensplit_generation == generation)
                [self axs_opensplit_invalidateUnexpectedly:axs_opensplit_error(14, @"Resize settings completion timed out.")];
        });
        // Frozen synchronous interface: YES means native update submitted, not
        // asynchronous acknowledgement. Timeouts invalidate instead of lying.
        return YES;
    } @catch (NSException *exception) {
        NSError *failure = axs_opensplit_error(7, exception.reason ?: @"Native resize exception.");
        if (error) *error = failure;
        if (submitted) [self axs_opensplit_invalidateUnexpectedly:failure];
        return NO;
    }
}
- (void)axs_opensplit_setFocused:(BOOL)focused {
    axs_opensplit_requireMain();
    if (!focused || !_axs_opensplit_active || _axs_opensplit_focusWarning) return;
    _axs_opensplit_focusWarning = YES;
    NSError *error = axs_opensplit_error(17, @"Remote keyboard focus routing is not established by the recovered native presenter API. Touch delivery is native; keyboard parity is not claimed.");
    NSLog(@"[OpenSplit] %@", error.localizedDescription);
    [NSNotificationCenter.defaultCenter postNotificationName:@"com.axs.opensplit.session-focus-unavailable"
                                                      object:self userInfo:@{@"error":error}];
}
- (void)axs_opensplit_releaseWithCompletion:(void (^)(NSError *))completion {
    axs_opensplit_requireMain();
    if (_axs_opensplit_restoring) {
        completion(axs_opensplit_error(18, @"A scene restoration is already in progress.")); return;
    }
    ++_axs_opensplit_generation;
    _axs_opensplit_active = NO;
    _axs_opensplit_opening = NO;
    [_axs_opensplit_timer invalidate];
    _axs_opensplit_timer = nil;
    _axs_opensplit_restoring = YES;
    id<AxsOpenSplitNativeScene> scene = _axs_opensplit_scene;
    id snapshot = _axs_opensplit_savedSettings;
    id<AxsOpenSplitNativePresenter> presenter = _axs_opensplit_presenter;
    UIView *view = _axs_opensplit_view;
    _axs_opensplit_view = nil;
    _axs_opensplit_presenter = nil;
    _axs_opensplit_presentationManager = nil;
    NSError *presenterError = nil;
    // Each operation has its own catch so one native exception cannot skip the
    // other release or prevent restoration of the captured system settings.
    if (presenter && (!axs_opensplit_signature(presenter, @selector(deactivate), "v", @[]) ||
                      !axs_opensplit_signature(presenter, @selector(invalidate), "v", @[])))
        presenterError = axs_opensplit_error(19, @"Presenter lifecycle signature changed; unsupported cleanup calls were not invoked.");
    @try {
        if (axs_opensplit_signature(presenter, @selector(deactivate), "v", @[])) [presenter deactivate];
    } @catch (NSException *exception) { presenterError = axs_opensplit_error(19, exception.reason ?: @"Presenter deactivate failed."); }
    @try {
        if (axs_opensplit_signature(presenter, @selector(invalidate), "v", @[])) [presenter invalidate];
    } @catch (NSException *exception) { presenterError = axs_opensplit_error(19, exception.reason ?: @"Presenter invalidate failed."); }
    [view removeFromSuperview];
    BOOL restoreNeeded = _axs_opensplit_changedSettings && scene && snapshot;
    __weak typeof(self) weakSelf = self;
    __block BOOL finished = NO;
    __block void (^delivery)(NSError *) = [completion copy];
    void (^finish)(NSError *) = ^(NSError *restoreError) {
        if (finished) return;
        finished = YES;
        typeof(self) self = weakSelf;
        if (self) {
            if (self->_axs_opensplit_sceneID && [axs_opensplit_owners() objectForKey:self->_axs_opensplit_sceneID] == self)
                [axs_opensplit_owners() removeObjectForKey:self->_axs_opensplit_sceneID];
            self->_axs_opensplit_scene = nil;
            self->_axs_opensplit_sceneID = nil;
            self->_axs_opensplit_application = nil;
            self->_axs_opensplit_savedSettings = nil;
            self->_axs_opensplit_changedSettings = NO;
            self->_axs_opensplit_restoring = NO;
            self->_axs_opensplit_pid = 0;
        }
        void (^callback)(NSError *) = delivery;
        delivery = nil;
        if (callback) callback(restoreError ?: presenterError);
    };
    if (!restoreNeeded) { finish(nil); return; }
    NSString *restoringIdentifier = [_axs_opensplit_sceneID copy];
    [axs_opensplit_restoreQuarantine() addObject:restoringIdentifier];
    [axs_opensplit_restoreAcknowledged() removeObject:restoringIdentifier];
    @try {
        id currentScene = axs_opensplit_registeredScene(restoringIdentifier);
        id process = axs_opensplit_signature(scene, @selector(clientProcess), "@", @[]) ? [scene clientProcess] : nil;
        if (currentScene != scene || axs_opensplit_processID(process) != _axs_opensplit_pid ||
            !axs_opensplit_signature(process, @selector(bundleIdentifier), "@", @[]) ||
            ![[(id<AxsOpenSplitNativeApplication>)process bundleIdentifier] isEqualToString:_axs_opensplit_bundle]) {
            finish(axs_opensplit_error(20, @"Captured settings were not written into a replaced or unidentifiable scene/process.")); return;
        }
        if (!axs_opensplit_signature(scene, @selector(updateSettings:withTransitionContext:completion:), "v", @[@"@", @"@", @"@?"])) {
            finish(axs_opensplit_error(20, @"Cannot restore scene: native settings transaction is no longer available.")); return;
        }
        // Restore, never destroyScene/terminate/kill. Retain scene+snapshot until
        // submission; OS owns the scene and this session owns only its presenter.
        [scene updateSettings:snapshot withTransitionContext:nil completion:^{
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!axs_opensplit_pendingUpdates()[restoringIdentifier].count) {
                    [axs_opensplit_restoreAcknowledged() addObject:restoringIdentifier];
                    axs_opensplit_clearRestoredQuarantine(restoringIdentifier);
                } // Earlier unacknowledged writes: remain quarantined until SpringBoard reload.
                finish(axs_opensplit_pendingUpdates()[restoringIdentifier].count ?
                       axs_opensplit_error(20, @"Restore was acknowledged while earlier scene updates remain unacknowledged; fullscreen/reuse is blocked.") : nil);
            });
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            finish(axs_opensplit_error(20, @"Captured scene settings were submitted for restore, but acknowledgement timed out."));
        });
    } @catch (NSException *exception) {
        finish(axs_opensplit_error(20, exception.reason ?: @"Scene restoration exception."));
    }
}
- (void)axs_opensplit_close {
    axs_opensplit_requireMain();
    // Repeated close never submits another restore. Still cancel any queued
    // fullscreen activation/verification so a closed session cannot launch later.
    if (_axs_opensplit_restoring) { ++_axs_opensplit_generation; return; }
    if (!_axs_opensplit_opening && !_axs_opensplit_active && !_axs_opensplit_scene && !_axs_opensplit_presenter) {
        ++_axs_opensplit_generation; return;
    }
    void (^pending)(BOOL, NSError *) = _axs_opensplit_openCompletion;
    _axs_opensplit_openCompletion = nil;
    [self axs_opensplit_releaseWithCompletion:^(NSError *error) {
        if (pending) pending(NO, error ?: axs_opensplit_error(21, @"Session was closed before opening completed."));
        if (error) {
            NSLog(@"[OpenSplit] Restoration warning: %@", error.localizedDescription);
            [NSNotificationCenter.defaultCenter postNotificationName:@"com.axs.opensplit.session-restore-failed" object:self userInfo:@{@"error":error}];
        }
    }];
}
- (void)axs_opensplit_returnToFullscreenWithCompletion:(void (^)(BOOL, NSError *))completion {
    axs_opensplit_requireMain();
    if (!completion) return;
    if (!_axs_opensplit_active || ![self axs_opensplit_healthy]) {
        completion(NO, axs_opensplit_error(15, @"No live scene is available for fullscreen handoff.")); return;
    }
    id<AxsOpenSplitNativeLauncher> launcher = (id)UIApplication.sharedApplication;
    if (!axs_opensplit_signature(launcher, @selector(launchApplicationWithIdentifier:suspended:), @encode(BOOL), @[@"@", @(@encode(BOOL))]) ||
        !axs_opensplit_signature(launcher, @selector(_accessibilityFrontMostApplication), "@", @[])) {
        completion(NO, axs_opensplit_error(22, @"Native fullscreen activation/verification APIs are unavailable or incompatible.")); return;
    }
    __block BOOL delivered = NO;
    void (^finish)(BOOL, NSError *) = ^(BOOL success, NSError *failure) {
        if (delivered) return;
        delivered = YES;
        completion(success, failure);
        // Handoff already releases the native presenter. A failed activation
        // must remove its now-empty UI window instead of leaving stale content.
        if (!success && !self->_axs_opensplit_active && !self->_axs_opensplit_view)
            [NSNotificationCenter.defaultCenter postNotificationName:AxsOpenSplitSessionInvalidated
                                                              object:self userInfo:@{@"error":failure ?: axs_opensplit_error(23, @"Fullscreen handoff failed after detach.")}];
    };
    NSUInteger generation = _axs_opensplit_generation + 1;
    [self axs_opensplit_releaseWithCompletion:^(NSError *error) {
        if (error) { finish(NO, error); return; }
        if (generation != self->_axs_opensplit_generation) {
            finish(NO, axs_opensplit_error(21, @"Fullscreen request was cancelled.")); return;
        }
        @try {
            if (![launcher launchApplicationWithIdentifier:self->_axs_opensplit_bundle suspended:NO]) {
                finish(NO, axs_opensplit_error(6, @"SpringBoard rejected fullscreen activation.")); return;
            }
            [self axs_opensplit_verifyFullscreen:generation deadline:CACurrentMediaTime() + 4.0 completion:finish];
        } @catch (NSException *exception) {
            finish(NO, axs_opensplit_error(7, exception.reason ?: @"Fullscreen activation exception."));
        }
    }];
}
- (void)axs_opensplit_verifyFullscreen:(NSUInteger)generation deadline:(CFTimeInterval)deadline completion:(void (^)(BOOL, NSError *))completion {
    if (generation != _axs_opensplit_generation) {
        completion(NO, axs_opensplit_error(21, @"Fullscreen verification was cancelled.")); return;
    }
    @try {
        id<AxsOpenSplitNativeLauncher> launcher = (id)UIApplication.sharedApplication;
        if (!axs_opensplit_signature(launcher, @selector(_accessibilityFrontMostApplication), "@", @[])) {
            completion(NO, axs_opensplit_error(22, @"Foreground application verification API became incompatible.")); return;
        }
        id<AxsOpenSplitNativeApplication> front = [launcher _accessibilityFrontMostApplication];
        if (axs_opensplit_signature(front, @selector(bundleIdentifier), "@", @[]) &&
            [[front bundleIdentifier] isEqualToString:_axs_opensplit_bundle]) {
            NSError *discoveryError = nil;
            id<AxsOpenSplitNativeScene> scene = [AxsOpenSplitSceneSession axs_opensplit_discoverSceneForApplication:front diagnostics:nil error:&discoveryError];
            if (discoveryError) { completion(NO, discoveryError); return; }
            id process = axs_opensplit_signature(scene, @selector(clientProcess), "@", @[]) ? [scene clientProcess] : nil;
            pid_t pid = axs_opensplit_processID(process);
            if (pid > 0 && !(kill(pid, 0) == -1 && errno == ESRCH) &&
                axs_opensplit_signature(process, @selector(bundleIdentifier), "@", @[]) &&
                [[(id<AxsOpenSplitNativeApplication>)process bundleIdentifier] isEqualToString:_axs_opensplit_bundle]) {
                completion(YES, nil); return;
            }
        }
        if (CACurrentMediaTime() >= deadline) {
            completion(NO, axs_opensplit_error(23, @"Application activation was accepted, but foreground ownership was not observed before timeout.")); return;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self axs_opensplit_verifyFullscreen:generation deadline:deadline completion:completion];
        });
    } @catch (NSException *exception) {
        completion(NO, axs_opensplit_error(7, exception.reason ?: @"Fullscreen verification exception."));
    }
}
- (void)dealloc {
    [_axs_opensplit_timer invalidate];
    // Safety net for a caller that drops its last reference without close. No
    // self capture and no system-scene destruction. Normal close waits for ack.
    id<AxsOpenSplitNativePresenter> presenter = _axs_opensplit_presenter;
    UIView *view = _axs_opensplit_view;
    id<AxsOpenSplitNativeScene> scene = _axs_opensplit_scene;
    id snapshot = _axs_opensplit_changedSettings ? _axs_opensplit_savedSettings : nil;
    NSString *identifier = [_axs_opensplit_sceneID copy];
    NSString *bundle = [_axs_opensplit_bundle copy];
    pid_t originalPID = _axs_opensplit_pid;
    if (!presenter && !view && !snapshot) return;
    void (^cleanup)(void) = ^{
        @try {
            if (axs_opensplit_signature(presenter, @selector(deactivate), "v", @[])) [presenter deactivate];
        } @catch (NSException *exception) { NSLog(@"[OpenSplit] Dealloc deactivate: %@", exception.reason); }
        @try {
            if (axs_opensplit_signature(presenter, @selector(invalidate), "v", @[])) [presenter invalidate];
        } @catch (NSException *exception) { NSLog(@"[OpenSplit] Dealloc invalidate: %@", exception.reason); }
        [view removeFromSuperview];
        @try {
            if (!snapshot || !identifier.length) return;
            [axs_opensplit_restoreQuarantine() addObject:identifier];
            [axs_opensplit_restoreAcknowledged() removeObject:identifier];
            id current = axs_opensplit_registeredScene(identifier);
            id process = axs_opensplit_signature(scene, @selector(clientProcess), "@", @[]) ? [scene clientProcess] : nil;
            if (current != scene || originalPID <= 0 || axs_opensplit_processID(process) != originalPID ||
                !axs_opensplit_signature(process, @selector(bundleIdentifier), "@", @[]) ||
                ![[(id<AxsOpenSplitNativeApplication>)process bundleIdentifier] isEqualToString:bundle]) return;
            if (axs_opensplit_signature(scene, @selector(updateSettings:withTransitionContext:completion:), "v", @[@"@", @"@", @"@?"]))
                [scene updateSettings:snapshot withTransitionContext:nil completion:^{
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (!axs_opensplit_pendingUpdates()[identifier].count) {
                            [axs_opensplit_restoreAcknowledged() addObject:identifier];
                            axs_opensplit_clearRestoredQuarantine(identifier);
                        }
                    });
                }];
        } @catch (NSException *exception) { NSLog(@"[OpenSplit] Dealloc settings restore: %@", exception.reason); }
    };
    if (NSThread.isMainThread) cleanup(); else dispatch_async(dispatch_get_main_queue(), cleanup);
}
@end
