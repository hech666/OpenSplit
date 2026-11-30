#!/usr/bin/env python3
"""Compile actual Prefs objects only. No linking/signing/install/runtime claim."""
import argparse,hashlib,json,os,plistlib,struct,subprocess,tempfile
from pathlib import Path
root=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();p.add_argument('--compiler',required=True);p.add_argument('--sdk',type=Path,required=True);p.add_argument('--theos',type=Path,required=True);p.add_argument('--headers',type=Path);p.add_argument('--out',type=Path);p.add_argument('--report',type=Path);a=p.parse_args()
out=a.out or Path(tempfile.mkdtemp(prefix='axs-opensplit-prefs-'));out.mkdir(parents=True,exist_ok=True)
report={'scope':'actual arm64e object compilation only; not production ABI/link/package/device verification','compiler':subprocess.check_output([a.compiler,'--version'],text=True),'sdk_metadata':plistlib.loads((a.sdk/'SDKSettings.plist').read_bytes()).get('Version'),'objects':[]}
code=0
for src in sorted((root/'AxsOpenSplitPrefs').glob('*.m')):
 obj=out/(src.stem+'.o');log=out/(src.stem+'.log')
 cmd=[a.compiler,'-x','objective-c','-target','arm64e-apple-ios16.0','-isysroot',str(a.sdk),'-fobjc-arc','-fblocks','-Wall','-Wextra','-DTHEOS_PACKAGE_SCHEME_ROOTHIDE=1']
 if a.headers:cmd+=['-I'+str(a.headers)]
 cmd+=['-I'+str(a.theos/'vendor/include'),'-c',str(src),'-o',str(obj)]
 r=subprocess.run(cmd,text=True,capture_output=True);log.write_text(r.stdout+r.stderr);print(r.stdout+r.stderr,end='')
 item={'source':str(src.relative_to(root)),'command':cmd,'exit':r.returncode,'warnings':r.stderr.count('warning:'),'log':str(log)}
 if r.returncode:code=r.returncode
 else:
  data=obj.read_bytes();header=struct.unpack_from('<8I',data)
  if header[0]!=0xfeedfacf or header[1]!=0x100000c or header[2]&0xffffff!=2:raise RuntimeError('Object is not thin arm64e')
  item.update(object=str(obj),sha256=hashlib.sha256(data).hexdigest(),cpu_subtype=hex(header[2]))
 report['objects'].append(item)
text=json.dumps(report,indent=2,ensure_ascii=False)+'\n';print(text)
if a.report:a.report.write_text(text)
raise SystemExit(code)
