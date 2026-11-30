#!/usr/bin/env python3
"""Read-only readiness inspection; never installs or executes iOS code."""
import argparse,json,os,platform,plistlib,shutil,subprocess
from pathlib import Path
p=argparse.ArgumentParser();p.add_argument('--require-build',action='store_true');a=p.parse_args()
theos=Path(os.environ.get('THEOS','/var/minis/shared/toolchains/theos'))
sdk=theos/'sdks/iPhoneOS16.5.sdk'
checks={str(x):x.exists() for x in [theos/'makefiles/common.mk',theos/'vendor/mod/roothide',theos/'vendor/include/roothide.h',sdk/'SDKSettings.plist']}
commands={x:shutil.which(x) for x in ['make','perl','python3','dpkg-deb','ldid','xcrun']}
metadata={}
if (sdk/'SDKSettings.plist').exists():
 d=plistlib.loads((sdk/'SDKSettings.plist').read_bytes());metadata={k:d.get(k) for k in ['Version','DisplayName','CanonicalName']}
clang=''
if commands['xcrun']:
 r=subprocess.run(['xcrun','clang','--version'],text=True,capture_output=True);clang=r.stdout.strip()
ready=platform.system()=='Darwin' and all(checks.values()) and all(commands.values()) and 'Apple clang' in clang
print(json.dumps({'host':platform.platform(),'theos':str(theos),'checks':checks,'commands':commands,'sdk_metadata':metadata,'compiler':clang,'production_build_ready':ready,'note':'Readiness only; no compiler/link/package/runtime success implied. Linux cross compilers are not the production Apple arm64e ABI proof.'},indent=2))
raise SystemExit(0 if ready or not a.require_build else 1)
