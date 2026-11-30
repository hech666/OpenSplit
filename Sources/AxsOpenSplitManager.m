#import "AxsOpenSplitManager.h"
#import "AxsOpenSplitConfig.h"
#import "AxsOpenSplitSceneSession.h"
#import "AxsOpenSplitWindow.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <CoreFoundation/CoreFoundation.h>
#import <math.h>

// Optional private queries are object-returning/no-argument only; all are runtime checked.
static id axs_opensplit_query(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (!object || ![object respondsToSelector:selector]) return nil;
    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    if (signature.numberOfArguments != 2 || signature.methodReturnType[0] != '@') return nil;
    @try { return ((id(*)(id,SEL))objc_msgSend)(object, selector); }
    @catch (__unused NSException *exception) { return nil; }
}
@interface AxsOpenSplitHitView : UIView @end
@implementation AxsOpenSplitHitView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *result = [super hitTest:point withEvent:event];
    return result == self ? nil : result;
}
@end
@interface AxsOpenSplitOverlay : UIWindow @end
@implementation AxsOpenSplitOverlay
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *result = [super hitTest:point withEvent:event];
    return result == self || result == self.rootViewController.view ? nil : result;
}
@end
@interface AxsOpenSplitRootController : UIViewController
@property(nonatomic,copy) void (^axs_opensplit_boundsChanged)(void);
@end
@implementation AxsOpenSplitRootController
- (void)loadView { self.view = [[AxsOpenSplitHitView alloc] initWithFrame:UIScreen.mainScreen.bounds]; self.view.backgroundColor = UIColor.clearColor; }
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; if (self.axs_opensplit_boundsChanged) self.axs_opensplit_boundsChanged(); }
- (BOOL)prefersStatusBarHidden { return NO; }
- (BOOL)shouldAutorotate { return YES; }
@end
@interface AxsOpenSplitRecord : NSObject
@property(nonatomic,strong) AxsOpenSplitSceneSession *session;
@property(nonatomic,strong) AxsOpenSplitWindow *window;
@property(nonatomic,copy) NSString *title;
@property(nonatomic,assign) BOOL closed;
@property(nonatomic,copy) NSDictionary *acceptedLayout;
@property(nonatomic,assign) BOOL restoringLayout;
@property(nonatomic,assign) BOOL pendingContentLayout;
@end
@implementation AxsOpenSplitRecord @end
@interface AxsOpenSplitPicker : UITableViewController <UISearchResultsUpdating>
@property(nonatomic,copy) void (^axs_opensplit_selected)(NSString *, NSString *);
@property(nonatomic,copy) void (^axs_opensplit_cancelled)(void);
@property(nonatomic,strong) NSArray<NSDictionary *> *axs_opensplit_apps;
@property(nonatomic,strong) NSArray<NSDictionary *> *axs_opensplit_filtered;
@property(nonatomic,strong) UISearchController *axs_opensplit_search;
@end
@implementation AxsOpenSplitPicker
- (void)viewDidLoad {
    [super viewDidLoad]; self.title = @"选择分屏 App";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(axs_opensplit_cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"输入标识" style:UIBarButtonItemStylePlain target:self action:@selector(axs_opensplit_enterIdentifier)];
    self.axs_opensplit_search = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.axs_opensplit_search.obscuresBackgroundDuringPresentation = NO;
    self.axs_opensplit_search.searchResultsUpdater = self;
    self.navigationItem.searchController = self.axs_opensplit_search;
    self.definesPresentationContext = YES;
    self.axs_opensplit_apps = @[]; self.axs_opensplit_filtered = @[];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSMutableArray *apps = [NSMutableArray array];
        id workspace = axs_opensplit_query(NSClassFromString(@"LSApplicationWorkspace"), @"defaultWorkspace");
        id proxies = axs_opensplit_query(workspace, @"allInstalledApplications");
        if ([proxies isKindOfClass:NSArray.class]) {
            for (id proxy in proxies) {
                NSString *identifier = axs_opensplit_query(proxy, @"applicationIdentifier");
                NSString *title = axs_opensplit_query(proxy, @"localizedName");
                id tags = axs_opensplit_query(proxy, @"appTags");
                if (![identifier isKindOfClass:NSString.class] || !identifier.length || [identifier isEqualToString:@"com.apple.springboard"]) continue;
                if ([tags isKindOfClass:NSArray.class] && [tags containsObject:@"hidden"]) continue;
                [apps addObject:@{@"identifier":identifier, @"title": [title isKindOfClass:NSString.class] && title.length ? title : identifier}];
            }
        }
        [apps sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"title"] localizedStandardCompare:b[@"title"]]; }];
        dispatch_async(dispatch_get_main_queue(), ^{ AxsOpenSplitPicker *owner = weakSelf; owner.axs_opensplit_apps = apps; [owner updateSearchResultsForSearchController:owner.axs_opensplit_search]; });
    });
}
- (void)axs_opensplit_cancel { if (self.axs_opensplit_cancelled) self.axs_opensplit_cancelled(); }
- (void)axs_opensplit_enterIdentifier {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"输入 App Bundle ID" message:@"应用列表不可用时可在这里指定已安装 App；例如 com.apple.mobilesafari。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.placeholder = @"com.apple.mobilesafari"; field.autocapitalizationType = UITextAutocapitalizationTypeNone; field.autocorrectionType = UITextAutocorrectionTypeNo; }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"打开" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) { NSString *identifier = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; if (identifier.length && weakSelf.axs_opensplit_selected) weakSelf.axs_opensplit_selected(identifier, identifier); }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    NSString *query = searchController.searchBar.text ?: @"";
    self.axs_opensplit_filtered = query.length ? [self.axs_opensplit_apps filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *app, __unused NSDictionary *bindings) { return [app[@"title"] localizedCaseInsensitiveContainsString:query] || [app[@"identifier"] localizedCaseInsensitiveContainsString:query]; }]] : self.axs_opensplit_apps;
    [self.tableView reloadData];
}
- (NSInteger)tableView:(__unused UITableView *)tableView numberOfRowsInSection:(__unused NSInteger)section { return (NSInteger)self.axs_opensplit_filtered.count; }
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"OpenSplitApp"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"OpenSplitApp"];
    NSDictionary *app = self.axs_opensplit_filtered[(NSUInteger)indexPath.row]; cell.textLabel.text = app[@"title"]; cell.detailTextLabel.text = app[@"identifier"]; return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES]; NSDictionary *app = self.axs_opensplit_filtered[(NSUInteger)indexPath.row];
    if (self.axs_opensplit_selected) self.axs_opensplit_selected(app[@"identifier"], app[@"title"]);
}
@end

@interface AxsOpenSplitManager () <AxsOpenSplitWindowDelegate, UIAdaptivePresentationControllerDelegate>
@property(nonatomic,strong) AxsOpenSplitOverlay *axs_opensplit_overlay;
@property(nonatomic,strong) AxsOpenSplitRootController *axs_opensplit_root;
@property(nonatomic,strong) NSMutableArray<AxsOpenSplitRecord *> *axs_opensplit_records;
@property(nonatomic,strong) NSMutableDictionary *axs_opensplit_layouts;
@property(nonatomic,weak) UIWindow *axs_opensplit_previousKeyWindow;
@property(nonatomic,assign) BOOL axs_opensplit_locked;
@property(nonatomic,assign) NSUInteger axs_opensplit_uiEpoch;
@property(nonatomic,copy) NSString *axs_opensplit_pendingError;
@end
@implementation AxsOpenSplitManager
+ (instancetype)axs_opensplit_sharedManager { static AxsOpenSplitManager *manager; static dispatch_once_t once; dispatch_once(&once, ^{ manager = [self new]; }); return manager; }
- (instancetype)init {
    if ((self = [super init])) {
        _axs_opensplit_records = [NSMutableArray array];
        NSDictionary *stored = [NSDictionary dictionaryWithContentsOfFile:[self axs_opensplit_layoutPath]];
        id entries = [stored[@"version"] isEqual:@1] ? stored[@"apps"] : nil;
        _axs_opensplit_layouts = [entries isKindOfClass:NSDictionary.class] ? [entries mutableCopy] : [NSMutableDictionary dictionary];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(axs_opensplit_sessionLayoutConfirmed:) name:@"com.axs.opensplit.session-layout-confirmed" object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(axs_opensplit_sessionInvalidated:) name:@"com.axs.opensplit.session-invalidated" object:nil];
    } return self;
}
- (NSString *)axs_opensplit_layoutPath { return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches/com.axs.opensplit.layouts.plist"]; }
- (void)axs_opensplit_makeOverlay {
    if (self.axs_opensplit_overlay) return;
    UIWindowScene *windowScene = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) if ([scene isKindOfClass:UIWindowScene.class] && scene.activationState == UISceneActivationStateForegroundActive) { windowScene = (UIWindowScene *)scene; break; }
    self.axs_opensplit_overlay = windowScene ? [[AxsOpenSplitOverlay alloc] initWithWindowScene:windowScene] : [[AxsOpenSplitOverlay alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.axs_opensplit_overlay.frame = UIScreen.mainScreen.bounds;
    self.axs_opensplit_overlay.windowLevel = UIWindowLevelNormal + 100;
    self.axs_opensplit_overlay.backgroundColor = UIColor.clearColor;
    self.axs_opensplit_root = [AxsOpenSplitRootController new];
    self.axs_opensplit_overlay.rootViewController = self.axs_opensplit_root;
    __weak typeof(self) weakSelf = self;
    self.axs_opensplit_root.axs_opensplit_boundsChanged = ^{ AxsOpenSplitManager *owner = weakSelf; CGRect bounds = UIEdgeInsetsInsetRect(owner.axs_opensplit_root.view.bounds, owner.axs_opensplit_root.view.safeAreaInsets); for (AxsOpenSplitRecord *record in owner.axs_opensplit_records) [record.window axs_opensplit_constrainToBounds:bounds]; };
    self.axs_opensplit_overlay.hidden = NO; // Do not steal key status merely for displaying windows.
}
- (void)axs_opensplit_setLocked:(BOOL)locked {
    NSAssert(NSThread.isMainThread, @"OpenSplit manager must run on main");
    self.axs_opensplit_locked = locked;
    if (locked) {
        self.axs_opensplit_overlay.hidden = YES;
        [self.axs_opensplit_overlay resignKeyWindow];
        [self axs_opensplit_closeAll];
    }
}
- (BOOL)axs_opensplit_canPresent {
    if (axs_opensplit_isUILocked()) { [self axs_opensplit_setLocked:YES]; return NO; }
    self.axs_opensplit_locked = NO;
    return YES;
}
- (void)axs_opensplit_restoreKeyIfIdle:(AxsOpenSplitOverlay *)overlay epoch:(NSUInteger)epoch {
    if (epoch != self.axs_opensplit_uiEpoch || overlay != self.axs_opensplit_overlay || !overlay.isKeyWindow || self.axs_opensplit_root.presentedViewController || axs_opensplit_isUILocked()) return;
    UIWindow *previous = self.axs_opensplit_previousKeyWindow;
    if (previous && previous != overlay && !previous.hidden && previous.windowScene == overlay.windowScene) [previous makeKeyWindow];
    else [overlay resignKeyWindow];
    self.axs_opensplit_previousKeyWindow = nil;
}
- (void)axs_opensplit_modalFinished:(AxsOpenSplitOverlay *)overlay epoch:(NSUInteger)epoch {
    if (epoch != self.axs_opensplit_uiEpoch || overlay != self.axs_opensplit_overlay || ![self axs_opensplit_canPresent]) return;
    [self axs_opensplit_restoreKeyIfIdle:overlay epoch:epoch];
    NSString *error = self.axs_opensplit_pendingError;
    self.axs_opensplit_pendingError = nil;
    [self axs_opensplit_cleanupOverlayIfUnused];
    if (error.length) [self axs_opensplit_showError:error];
}
- (AxsOpenSplitRecord *)axs_opensplit_recordForWindow:(AxsOpenSplitWindow *)window { for (AxsOpenSplitRecord *record in self.axs_opensplit_records) if (record.window == window) return record; return nil; }
- (void)axs_opensplit_saveLayout:(AxsOpenSplitRecord *)record {
    if (!record.window || record.pendingContentLayout || record.restoringLayout || !axs_opensplit_persistLayout()) return;
    NSDictionary *layout = [record.window axs_opensplit_layoutRepresentation];
    if (![layout isKindOfClass:NSDictionary.class]) return;
    self.axs_opensplit_layouts[record.session.bundleIdentifier] = layout;
    NSError *error = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:@{@"version":@1, @"apps":self.axs_opensplit_layouts} format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
    if (data && ![data writeToFile:[self axs_opensplit_layoutPath] options:NSDataWritingAtomic error:&error]) NSLog(@"[OpenSplit] layout cache write failed: %@", error.localizedDescription);
}
- (void)axs_opensplit_cleanupOverlayIfUnused {
    if (self.axs_opensplit_records.count || self.axs_opensplit_root.presentedViewController) return;
    [self axs_opensplit_restoreKeyIfIdle:self.axs_opensplit_overlay epoch:self.axs_opensplit_uiEpoch];
    self.axs_opensplit_overlay.hidden = YES; self.axs_opensplit_overlay = nil; self.axs_opensplit_root = nil;
}
- (void)axs_opensplit_removeRecord:(AxsOpenSplitRecord *)record {
    if (!record || record.closed) return;
    [self axs_opensplit_saveLayout:record]; record.closed = YES;
    record.window.delegate = nil; [record.window removeFromSuperview];
    [record.session axs_opensplit_close]; [self.axs_opensplit_records removeObjectIdenticalTo:record];
    [self axs_opensplit_cleanupOverlayIfUnused];
}
- (void)axs_opensplit_closeAll {
    ++self.axs_opensplit_uiEpoch;
    self.axs_opensplit_pendingError = nil;
    self.axs_opensplit_overlay.hidden = YES;
    [self.axs_opensplit_overlay resignKeyWindow];
    UIViewController *presented = self.axs_opensplit_root.presentedViewController;
    [presented dismissViewControllerAnimated:NO completion:nil];
    for (AxsOpenSplitRecord *record in self.axs_opensplit_records.copy) [self axs_opensplit_removeRecord:record];
    [self axs_opensplit_restoreKeyIfIdle:self.axs_opensplit_overlay epoch:self.axs_opensplit_uiEpoch];
    self.axs_opensplit_overlay.hidden = YES; self.axs_opensplit_overlay = nil; self.axs_opensplit_root = nil;
}
- (void)axs_opensplit_configurationChanged {
    if (!axs_opensplit_enabled()) { [self axs_opensplit_closeAll]; return; }
    if (axs_opensplit_singleWindow()) {
        BOOL keptReady = NO, keptPending = NO;
        for (AxsOpenSplitRecord *record in [(NSArray *)self.axs_opensplit_records.copy reverseObjectEnumerator]) {
            if (record.window) { if (keptReady) [self axs_opensplit_removeRecord:record]; else keptReady = YES; }
            else { if (keptPending) [self axs_opensplit_removeRecord:record]; else keptPending = YES; }
        }
        return;
    }
    NSUInteger limit = axs_opensplit_windowLimit();
    while (limit && self.axs_opensplit_records.count > limit) [self axs_opensplit_removeRecord:self.axs_opensplit_records.firstObject];
}
- (void)axs_opensplit_sessionInvalidated:(NSNotification *)note {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self axs_opensplit_sessionInvalidated:note]; }); return; }
    for (AxsOpenSplitRecord *record in self.axs_opensplit_records.copy) if (record.session == note.object) {
        [self axs_opensplit_removeRecord:record];
        NSError *error = note.userInfo[@"error"];
        if ([error isKindOfClass:NSError.class] && axs_opensplit_enabled() && [self axs_opensplit_canPresent]) [self axs_opensplit_showError:error.localizedDescription];
    }
}
- (void)axs_opensplit_sessionLayoutConfirmed:(NSNotification *)note {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self axs_opensplit_sessionLayoutConfirmed:note]; }); return; }
    for (AxsOpenSplitRecord *record in self.axs_opensplit_records.copy) {
        if (record.session != note.object || record.closed || !record.pendingContentLayout) continue;
        if (![self axs_opensplit_canPresent] || !axs_opensplit_enabled()) return;
        NSDictionary *layout = [record.window axs_opensplit_layoutRepresentation];
        if (fabs([layout[@"sceneWidth"] doubleValue] - [note.userInfo[@"width"] doubleValue]) > .5 ||
            fabs([layout[@"sceneHeight"] doubleValue] - [note.userInfo[@"height"] doubleValue]) > .5 ||
            [layout[@"orientation"] integerValue] != [note.userInfo[@"orientation"] integerValue]) continue;
        record.pendingContentLayout = NO;
        record.acceptedLayout = layout;
        [self axs_opensplit_saveLayout:record];
    }
}
- (void)axs_opensplit_captureKeyWindow {
    if (self.axs_opensplit_overlay.isKeyWindow) return;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) if ([scene isKindOfClass:UIWindowScene.class]) for (UIWindow *window in ((UIWindowScene *)scene).windows) if (window.isKeyWindow && window != self.axs_opensplit_overlay && !window.hidden && window.windowScene == self.axs_opensplit_overlay.windowScene) self.axs_opensplit_previousKeyWindow = window;
}
- (void)axs_opensplit_showError:(NSString *)message {
    if (![self axs_opensplit_canPresent]) return;
    [self axs_opensplit_makeOverlay];
    UIViewController *presenter = self.axs_opensplit_root;
    if (presenter.presentedViewController) { self.axs_opensplit_pendingError = message; NSLog(@"[OpenSplit] %@", message); return; }
    [self axs_opensplit_captureKeyWindow]; [self.axs_opensplit_overlay makeKeyWindow];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"自由分屏" message:message preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    __weak AxsOpenSplitOverlay *overlay = self.axs_opensplit_overlay;
    __weak UIViewController *presenterRef = presenter;
    NSUInteger epoch = self.axs_opensplit_uiEpoch;
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [presenterRef dismissViewControllerAnimated:YES completion:^{ [weakSelf axs_opensplit_modalFinished:overlay epoch:epoch]; }];
    }]];
    [presenter presentViewController:alert animated:YES completion:nil];
}
- (void)axs_opensplit_openApplication:(NSString *)identifier title:(NSString *)title {
    NSAssert(NSThread.isMainThread, @"OpenSplit manager must run on main");
    if (![self axs_opensplit_canPresent] || !axs_opensplit_enabled()) return;
    if (![identifier isKindOfClass:NSString.class] || !identifier.length || identifier.length > 255 || [identifier isEqualToString:@"com.apple.springboard"] || [identifier rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound) { [self axs_opensplit_showError:@"App 标识无效。"]; return; }
    for (AxsOpenSplitRecord *existing in self.axs_opensplit_records) if ([existing.session.bundleIdentifier isEqualToString:identifier]) { if (existing.window) [self axs_opensplit_windowRequestsFocus:existing.window]; return; }
    NSUInteger limit = axs_opensplit_singleWindow() ? 1 : axs_opensplit_windowLimit();
    // Keep the old window until a replacement has a real presentation view.
    if (!axs_opensplit_singleWindow() && limit && self.axs_opensplit_records.count >= limit) { [self axs_opensplit_showError:@"已达到在线窗口上限，请先关闭一个窗口。"]; return; }
    if (axs_opensplit_singleWindow()) for (AxsOpenSplitRecord *pending in self.axs_opensplit_records.copy) if (!pending.window) [self axs_opensplit_removeRecord:pending];
    [self axs_opensplit_makeOverlay];
    AxsOpenSplitRecord *record = [AxsOpenSplitRecord new];
    record.title = title.length ? title : identifier;
    record.session = [[AxsOpenSplitSceneSession alloc] initWithBundleIdentifier:identifier];
    [self.axs_opensplit_records addObject:record];
    CGSize size = UIScreen.mainScreen.bounds.size;
    if (size.width > size.height) size = CGSizeMake(size.height, size.width);
    __weak typeof(self) weakSelf = self;
    [record.session axs_opensplit_openWithSize:size completion:^(BOOL success, NSError *error) {
        AxsOpenSplitManager *owner = weakSelf;
        if (!owner || record.closed || ![owner.axs_opensplit_records containsObject:record]) { [record.session axs_opensplit_close]; return; }
        if (![owner axs_opensplit_canPresent]) return;
        if (!success || !record.session.presentationView || !axs_opensplit_enabled()) {
            [owner axs_opensplit_removeRecord:record];
            if (!owner.axs_opensplit_locked && axs_opensplit_enabled()) [owner axs_opensplit_showError:error.localizedDescription ?: @"没有取得可交互的 App 场景，未创建空白窗口。"];
            return;
        }
        if (axs_opensplit_singleWindow()) for (AxsOpenSplitRecord *previous in owner.axs_opensplit_records.copy) if (previous != record) [owner axs_opensplit_removeRecord:previous];
        NSDictionary *savedLayout = [owner.axs_opensplit_layouts[identifier] copy];
        AxsOpenSplitWindow *window = [[AxsOpenSplitWindow alloc] initWithBundleIdentifier:identifier sceneSize:size];
        record.window = window; window.delegate = owner;
        [window axs_opensplit_setTitle:record.title];
        [window axs_opensplit_attachPresentationView:record.session.presentationView];
        [owner.axs_opensplit_root.view addSubview:window];
        CGRect available = UIEdgeInsetsInsetRect(owner.axs_opensplit_root.view.bounds, owner.axs_opensplit_root.view.safeAreaInsets);
        window.center = CGPointMake(CGRectGetMidX(available), CGRectGetMidY(available));
        [window axs_opensplit_constrainToBounds:available];
        record.acceptedLayout = [window axs_opensplit_layoutRepresentation];
        NSDictionary *layout = savedLayout;
        if (axs_opensplit_persistLayout() && [layout isKindOfClass:NSDictionary.class]) [window axs_opensplit_applyLayoutRepresentation:layout];
        [window axs_opensplit_constrainToBounds:available];
        if (!record.pendingContentLayout) record.acceptedLayout = [window axs_opensplit_layoutRepresentation];
        [owner axs_opensplit_windowRequestsFocus:window];
    }];
}
- (void)axs_opensplit_showPicker {
    if (![self axs_opensplit_canPresent]) return;
    if (!axs_opensplit_enabled()) { [self axs_opensplit_showError:@"请先在设置 → 自由分屏中打开总开关。"]; return; }
    [self axs_opensplit_makeOverlay];
    if (self.axs_opensplit_root.presentedViewController) return;
    [self axs_opensplit_captureKeyWindow]; [self.axs_opensplit_overlay makeKeyWindow];
    AxsOpenSplitPicker *picker = [[AxsOpenSplitPicker alloc] initWithStyle:UITableViewStyleInsetGrouped];
    __weak typeof(self) weakSelf = self;
    __weak AxsOpenSplitRootController *root = self.axs_opensplit_root;
    __weak AxsOpenSplitOverlay *overlay = self.axs_opensplit_overlay;
    __weak AxsOpenSplitPicker *pickerRef = picker;
    NSUInteger epoch = self.axs_opensplit_uiEpoch;
    void (^dismiss)(dispatch_block_t) = ^(dispatch_block_t completion) {
        AxsOpenSplitManager *owner = weakSelf;
        if (!owner || epoch != owner.axs_opensplit_uiEpoch || root != owner.axs_opensplit_root || overlay != owner.axs_opensplit_overlay) return;
        pickerRef.axs_opensplit_selected = nil; pickerRef.axs_opensplit_cancelled = nil;
        [root dismissViewControllerAnimated:YES completion:^{
            if (epoch != owner.axs_opensplit_uiEpoch || root != owner.axs_opensplit_root || overlay != owner.axs_opensplit_overlay || ![owner axs_opensplit_canPresent]) return;
            [owner axs_opensplit_restoreKeyIfIdle:overlay epoch:epoch];
            if (completion && axs_opensplit_enabled()) completion();
            [owner axs_opensplit_modalFinished:overlay epoch:epoch];
        }];
    };
    picker.axs_opensplit_cancelled = ^{ dismiss(nil); };
    picker.axs_opensplit_selected = ^(NSString *identifier, NSString *appTitle) { dismiss(^{ [weakSelf axs_opensplit_openApplication:identifier title:appTitle]; }); };
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:picker];
    [self.axs_opensplit_root presentViewController:navigation animated:YES completion:nil];
    navigation.presentationController.delegate = self;
}
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    if (presentationController.presentingViewController != self.axs_opensplit_root) return;
    [self axs_opensplit_modalFinished:self.axs_opensplit_overlay epoch:self.axs_opensplit_uiEpoch];
}
- (void)axs_opensplit_windowRequestsClose:(AxsOpenSplitWindow *)window { [self axs_opensplit_removeRecord:[self axs_opensplit_recordForWindow:window]]; }
- (void)axs_opensplit_windowRequestsFullscreen:(AxsOpenSplitWindow *)window {
    if (![self axs_opensplit_canPresent]) return;
    AxsOpenSplitRecord *record = [self axs_opensplit_recordForWindow:window];
    if (!record || record.closed) return;
    window.userInteractionEnabled = NO;
    __weak typeof(self) weakSelf = self;
    [record.session axs_opensplit_returnToFullscreenWithCompletion:^(BOOL success, NSError *error) {
        if (record.closed || ![weakSelf axs_opensplit_canPresent]) return;
        window.userInteractionEnabled = YES;
        if (success) [weakSelf axs_opensplit_removeRecord:record];
        else [weakSelf axs_opensplit_showError:error.localizedDescription ?: @"未能恢复全屏，请关闭分屏后从桌面打开 App。"];
    }];
}
- (void)axs_opensplit_windowRequestsFocus:(AxsOpenSplitWindow *)window {
    if (![self axs_opensplit_canPresent]) return;
    for (AxsOpenSplitRecord *record in self.axs_opensplit_records.copy) { BOOL focused = record.window == window; [record.window axs_opensplit_setFocused:focused]; [record.session axs_opensplit_setFocused:focused]; }
    [window.superview bringSubviewToFront:window];
}
- (void)axs_opensplit_window:(AxsOpenSplitWindow *)window requestsContentSize:(CGSize)size orientation:(UIInterfaceOrientation)orientation {
    AxsOpenSplitRecord *record = [self axs_opensplit_recordForWindow:window];
    NSError *error = nil;
    if (!record || record.closed || record.restoringLayout || ![self axs_opensplit_canPresent]) return;
    record.pendingContentLayout = YES;
    if (![record.session axs_opensplit_resizeToSize:size orientation:orientation error:&error]) {
        if (record.closed) return;
        record.pendingContentLayout = NO;
        record.restoringLayout = YES;
        if (record.acceptedLayout) [window axs_opensplit_applyLayoutRepresentation:record.acceptedLayout];
        record.restoringLayout = NO;
        [self axs_opensplit_showError:error.localizedDescription ?: @"App 场景不支持此次尺寸或方向调整，已还原窗口。"];
    } // YES is submission only; session-layout-confirmed commits the cache.
}
- (void)axs_opensplit_windowDidChangeLayout:(AxsOpenSplitWindow *)window {
    AxsOpenSplitRecord *record = [self axs_opensplit_recordForWindow:window];
    if (!record || record.closed || record.restoringLayout || record.pendingContentLayout) return;
    record.acceptedLayout = [window axs_opensplit_layoutRepresentation];
    [self axs_opensplit_saveLayout:record];
}
@end
