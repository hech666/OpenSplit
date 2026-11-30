// TEST-ONLY doubles; never compiled into the injected tweak or deb.
@interface UIApplicationSceneSpecification : NSObject @end
@implementation UIApplicationSceneSpecification @end
@interface TestProcess : NSObject
@property(nonatomic,copy) NSString *bundleIdentifier;
@property(nonatomic) int pid;
@end
@implementation TestProcess @end
@interface TestBadPID : NSObject
@property(nonatomic,copy) NSString *bundleIdentifier;
@property(nonatomic) double pid;
@end
@implementation TestBadPID @end
@interface TestScene : NSObject
@property(nonatomic,copy) NSString *identifier;
@property(nonatomic,strong) id clientProcess;
@property(nonatomic,strong) id specification;
@end
@implementation TestScene @end
@interface TestHandle : NSObject
@property(nonatomic,copy) NSString *sceneIdentifier;
@property(nonatomic,strong) id sceneIfExists;
@end
@implementation TestHandle @end
@interface SBDeviceApplicationSceneEntity : NSObject
@property(nonatomic,strong) id sceneHandle;
+ (id)defaultEntityWithApplicationForMainDisplay:(id)application;
@end
static SBDeviceApplicationSceneEntity *testEntity;
static BOOL testThrowEntity;
@implementation SBDeviceApplicationSceneEntity
+ (id)defaultEntityWithApplicationForMainDisplay:(id)application {
    (void)application;
    if (testThrowEntity) [NSException raise:@"TestFactoryException" format:@"test only"];
    return testEntity;
}
@end
@interface FBSceneManager : NSObject
@property(nonatomic,strong) NSMutableDictionary *registry;
@property(nonatomic,strong) id candidates;
+ (id)sharedInstance;
- (id)sceneWithIdentifier:(NSString *)identifier;
- (id)scenesMatchingPredicate:(id)predicate;
@end
static FBSceneManager *testManager;
@implementation FBSceneManager
+ (id)sharedInstance { return testManager; }
- (id)sceneWithIdentifier:(NSString *)identifier { return self.registry[identifier]; }
- (id)scenesMatchingPredicate:(id)predicate { (void)predicate; return self.candidates; }
@end
@interface TestApplication : NSObject
@property(nonatomic,copy) NSString *bundleIdentifier;
@property(nonatomic,strong) id base;
@property(nonatomic,strong) id mainScene;
- (id)_baseSceneIdentifier;
@end
@implementation TestApplication
- (id)_baseSceneIdentifier { return self.base; }
@end
static TestScene *makeScene(NSString *identifier, NSString *bundle) {
    TestProcess *process = [TestProcess new];
    process.bundleIdentifier = bundle; process.pid = getpid();
    TestScene *scene = [TestScene new]; scene.identifier = identifier;
    scene.clientProcess = process; scene.specification = [UIApplicationSceneSpecification new];
    testManager.registry[identifier] = scene; return scene;
}
static void primary(TestScene *scene, NSString *identifier) {
    TestHandle *handle = [TestHandle new]; handle.sceneIdentifier = identifier; handle.sceneIfExists = scene;
    testEntity = [SBDeviceApplicationSceneEntity new]; testEntity.sceneHandle = handle;
}
#define CHECK(value, label) do { checks++; if (!(value)) { fprintf(stderr,"FAIL: %s\n",label); return 1; } } while (0)
int main(void) { @autoreleasepool {
    unsigned checks = 0;
    testManager = [FBSceneManager new]; testManager.registry = [NSMutableDictionary dictionary];
    testManager.candidates = @[];
    TestApplication *app = [TestApplication new]; app.bundleIdentifier = @"test.target"; app.base = @"base-not-real-scene-id";
    NSMutableDictionary *diag = [NSMutableDictionary dictionary]; NSError *error = nil;
    TestScene *a = makeScene(@"real-scene-A",app.bundleIdentifier);
    primary(a,a.identifier);
    CHECK(discover((id)app,diag,&error) == a && !error,"primary handle resolves real ID despite base mismatch");
    CHECK([diag[@"handle"] isEqual:@"live"],"handle path is actually used");
    testEntity = nil;
    testManager.candidates = @[a];
    CHECK(discover((id)app,diag,&error) == a && !error,"unique UIKit process-bound fallback");
    CHECK([diag[@"base"] isEqual:@"scene=nil"],"unregistered base diagnosed separately");
    CHECK([diag[@"enumeration"] isEqual:@"live_matches=1"],"unique fallback count");
    TestScene *b = makeScene(@"real-scene-B",app.bundleIdentifier);
    testManager.candidates = @[a,b];
    CHECK(!discover((id)app,diag,&error) && error.code == 26,"multiple app scenes fail closed");
    primary(a,a.identifier);
    CHECK(discover((id)app,diag,&error) == a && !error,"verified primary beats ambiguous enumeration");
    NSString *captured = [a.identifier copy]; primary(b,b.identifier);
    CHECK(axs_opensplit_registeredScene(captured) == a,"pinned health lookup does not switch default");
    testManager.registry[captured] = b;
    CHECK(axs_opensplit_registeredScene(captured) != a,"same-ID replacement fails pointer identity");
    testManager.registry[captured] = a;
    primary(a,@"wrong-handle-id"); testManager.candidates = @[];
    CHECK(!discover((id)app,diag,&error) && !error,"mismatched handle never accepted");
    CHECK([diag[@"handle"] isEqual:@"scene_identifier_mismatch"],"handle mismatch diagnostic");
    primary(a,a.identifier); ((TestProcess *)a.clientProcess).pid = 0;
    CHECK(!discover((id)app,diag,&error),"PID zero is not live");
    CHECK([diag[@"handle"] hasPrefix:@"pid_unusable"],"PID failure is not scene=nil");
    ((TestProcess *)a.clientProcess).pid = getpid();
    ((TestProcess *)a.clientProcess).bundleIdentifier = @"other.app";
    CHECK(!discover((id)app,diag,&error),"wrong bundle rejected");
    ((TestProcess *)a.clientProcess).bundleIdentifier = app.bundleIdentifier;
    id savedProcess = a.clientProcess;
    TestBadPID *bad = [TestBadPID new]; bad.bundleIdentifier = app.bundleIdentifier; bad.pid = getpid(); a.clientProcess = bad;
    CHECK(!discover((id)app,diag,&error),"incompatible PID return ABI rejected");
    CHECK([diag[@"handle"] containsString:@"type=d"],"PID ABI is reported");
    a.clientProcess = savedProcess;
    testEntity = nil; testManager.candidates = @{@"not-a-scene-list":a};
    CHECK(!discover((id)app,diag,&error),"unknown collection kind rejected");
    CHECK([diag[@"enumeration"] isEqual:@"invalid_collection"],"unknown collection diagnosed");
    TestScene *other = makeScene(@"other-scene",@"other.app");
    testManager.candidates = [NSSet setWithObjects:other,a,nil];
    CHECK(discover((id)app,diag,&error) == a,"other app cannot be selected");
    testManager.candidates = [NSOrderedSet orderedSetWithObject:a];
    CHECK(discover((id)app,diag,&error) == a,"ordered collection accepted safely");
    testThrowEntity = YES; testManager.candidates = @[a];
    CHECK(discover((id)app,diag,&error) == a && !error,"factory exception permits independent verified fallback");
    CHECK([diag[@"exception"] hasPrefix:@"entity:"],"factory exception retained in diagnosis");
    testThrowEntity = NO; a.specification = [NSObject new];
    CHECK(!discover((id)app,diag,&error),"non-UIKit scene not selected by fallback");
    a.specification = [UIApplicationSceneSpecification new];
    app.mainScene = a; testManager.candidates = @[];
    CHECK(discover((id)app,diag,&error) == a,"verified legacy main scene remains supported");
    app.mainScene = nil; app.bundleIdentifier = @"";
    CHECK(!discover((id)app,diag,&error) && error.code == 4,"missing app identity fails before lookup");
    printf("PASS %u production-routing assertions; test doubles only; no device execution\n",checks);
    return 0;
}}
