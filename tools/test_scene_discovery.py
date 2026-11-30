#!/usr/bin/env python3
"""Run extracted production routing code against explicit Foundation-only doubles.
Not UIKit, private-API existence, cross-process hosting, or device validation.
"""
import hashlib,json,pathlib,subprocess,tempfile,sys
R=pathlib.Path(__file__).resolve().parents[1]
s=(R/'Sources/AxsOpenSplitSceneSession.m').read_text()
h=(R/'Headers/AxsOpenSplitSceneNative.h').read_text()
start='static pid_t axs_opensplit_processID(id process) {'
end='\n@interface AxsOpenSplitSceneSession () {'
assert s.count(start)==s.count(end)==1
helpers=s[s.index(start):s.index(end)]
sig='+ (id<AxsOpenSplitNativeScene>)axs_opensplit_discoverSceneForApplication:(id<AxsOpenSplitNativeApplication>)application diagnostics:(NSMutableDictionary *)diagnostics error:(NSError **)error {'
assert s.count(sig)==1
method=s[s.index(sig):s.index('\n- (void)axs_opensplit_pollForScene:',s.index(sig))]
method=method.replace(sig,'static id discover(id<AxsOpenSplitNativeApplication> application, NSMutableDictionary *diagnostics, NSError **error) {',1)
a=s.index('static NSString *const AxsOpenSplitSceneErrorDomain')
b=s.index('static BOOL axs_opensplit_sizeValid')
header=h.replace('#import <UIKit/UIKit.h>','#import <Foundation/Foundation.h>\n#import <CoreGraphics/CoreGraphics.h>')
fixture=(R/'tools/scene_discovery_tests.m').read_text()
with tempfile.TemporaryDirectory(prefix='opensplit-scene-test-') as d:
 p=pathlib.Path(d);src=p/'test.m';exe=p/'test'
 src.write_text(header+'\n#include <signal.h>\n#include <errno.h>\n#include <limits.h>\n#include <unistd.h>\n'+s[a:b]+helpers+method+'\n'+fixture)
 if '--emit' in sys.argv:
  pathlib.Path(sys.argv[sys.argv.index('--emit')+1]).write_text(src.read_text())
 if '--generate-only' in sys.argv:
  print(json.dumps({'generated_bytes':src.stat().st_size,'source_sha256':hashlib.sha256(s.encode()).hexdigest()}));sys.exit(0)
 cc=subprocess.check_output(['xcrun','--sdk','macosx','--find','clang'],text=True).strip()
 sdk=subprocess.check_output(['xcrun','--sdk','macosx','--show-sdk-path'],text=True).strip()
 subprocess.run([cc,'-isysroot',sdk,'-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror','-framework','Foundation','-framework','CoreGraphics',str(src),'-o',str(exe)],check=True)
 result=subprocess.run([str(exe)],check=True,text=True,capture_output=True)
 report={'suite':'production scene discovery with Foundation test doubles','production_source_sha256':hashlib.sha256(s.encode()).hexdigest(),'fixture_sha256':hashlib.sha256(fixture.encode()).hexdigest(),'result':result.stdout.strip(),'device_validation':False}
 (R/'scene-discovery-tests.json').write_text(json.dumps(report,indent=2));print(json.dumps(report,indent=2))
