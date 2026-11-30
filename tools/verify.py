#!/usr/bin/env python3
"""Static source/package checks, not a claim of working private APIs."""
import argparse,hashlib,io,json,plistlib,struct,subprocess,tarfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def require(ok,message):
 if not ok:raise ValueError(message)
def macho(data,name):
 require(data[:4]==b'\xcf\xfa\xed\xfe',name+': expected thin little-endian 64-bit Mach-O')
 _,cpu,sub,kind,ncmd,size,flags,reserved=struct.unpack_from('<8I',data)
 require(cpu==0x100000c and sub==0x80000002,name+': not modern arm64e')
 require(kind in (6,8),name+': expected MH_DYLIB or MH_BUNDLE')
 offset=32;minimum=None;imports=[]
 for _ in range(ncmd):
  cmd,length=struct.unpack_from('<II',data,offset);require(length>=8 and offset+length<=len(data),'Invalid load command')
  if cmd==0x32:
   plat,v=struct.unpack_from('<II',data,offset+8);require(plat==2,'Not device iOS');minimum=v
  if cmd==0x25:minimum=struct.unpack_from('<I',data,offset+8)[0]
  if cmd in (0xc,0x80000018,0x8000001f):
   off=struct.unpack_from('<I',data,offset+8)[0]
   imports.append(data[offset+off:offset+length].split(b'\0')[0].decode())
  offset+=length
 require(minimum==0x100000,name+': minimum iOS must be exactly 16.0')
 require(all('trollopen' not in x.lower() for x in imports),'Original binary dependency prohibited')
 return {'name':name,'cpu_subtype':hex(sub),'minimum_ios':'16.0','imports':imports,'sha256':hashlib.sha256(data).hexdigest()}
def source():
 build=(ROOT/'AxsOpenSplitBuild.mk').read_text();mk=(ROOT/'Makefile').read_text()
 require('ARCHS := arm64e' in build and 'iphone:clang:16.5:16.0' in build,'Shared target mismatch')
 require('Sources/*.m' in mk and 'Headers' in mk,'Missing source/header collection')
 require(all(x in mk for x in ['UIKit','Foundation','QuartzCore','CoreFoundation','substrate']),'Missing framework/library')
 filt=plistlib.loads((ROOT/'OpenSplit.plist').read_bytes())
 require(filt=={'Filter':{'Bundles':['com.apple.springboard']}},'Filter must be SpringBoard-only')
 info=plistlib.loads((ROOT/'AxsOpenSplitPrefs/Resources/Info.plist').read_bytes())
 require(info['NSPrincipalClass']=='AxsOpenSplitRootListController','Wrong own Prefs principal class')
 items=plistlib.loads((ROOT/'AxsOpenSplitPrefs/Resources/AxsOpenSplitRoot.plist').read_bytes())['items']
 defaults={x['key']:x['default'] for x in items if 'key' in x}
 require(defaults==dict(enabled=False,singleWindow=True,persistLayout=True,initialScale=.62,windowLimit=5,longPressEnabled=False,longPressDuration=.5),'Setting defaults drift')
 for f in [ROOT/'Makefile',ROOT/'AxsOpenSplitPrefs/Makefile',ROOT/'AxsOpenSplitBuild.mk']:
  require('-w ' not in f.read_text() and '-Wno-' not in f.read_text(),'Blanket warning suppression')
 entry=plistlib.loads((ROOT/'layout/Library/PreferenceLoader/Preferences/AxsOpenSplitPrefs.plist').read_bytes())
 require(entry['entry']['bundle']=='AxsOpenSplitPrefs','Wrong PreferenceLoader entry')
 return {'defaults':defaults,'sources':[str(x.relative_to(ROOT)) for x in sorted((ROOT/'Sources').glob('*.m'))]}
def package(path):
 fields=subprocess.check_output(['dpkg-deb','-f',str(path),'Package','Architecture'],text=True)
 require('com.axs.opensplit' in fields and 'iphoneos-arm64e' in fields,'Wrong package identity/architecture')
 raw=subprocess.check_output(['dpkg-deb','--fsys-tarfile',str(path)])
 results=[];found=set()
 with tarfile.open(fileobj=io.BytesIO(raw)) as tar:
  for member in tar:
   if not member.isfile():continue
   name=member.name;data=tar.extractfile(member).read();base=Path(name).name
   require('trollopen' not in name.lower(),'Original payload path prohibited')
   if data[:4] in (b'\xcf\xfa\xed\xfe',b'\xfe\xed\xfa\xcf',b'\xca\xfe\xba\xbe',b'\xbe\xba\xfe\xca'):
    require(base in ('OpenSplit.dylib','AxsOpenSplitPrefs'),'Unexpected executable payload: '+name)
    results.append(macho(data,name));found.add(base)
   if base=='OpenSplit.plist':
    require(plistlib.loads(data)=={'Filter':{'Bundles':['com.apple.springboard']}},'Packaged filter mismatch');found.add(base)
   if name.endswith('/PreferenceLoader/Preferences/AxsOpenSplitPrefs.plist'):found.add('loader')
 require(found=={'OpenSplit.dylib','AxsOpenSplitPrefs','OpenSplit.plist','loader'},'Missing or duplicate required payload: '+str(found))
 return {'file':str(path),'sha256':hashlib.sha256(path.read_bytes()).hexdigest(),'binaries':results}
p=argparse.ArgumentParser();p.add_argument('--source',action='store_true');p.add_argument('--packages',action='store_true');p.add_argument('--macho',type=Path);a=p.parse_args()
try:
 report={}
 if a.source:report['source']=source()
 if a.packages:
  packages=list((ROOT/'packages').glob('*.deb'));require(bool(packages),'No deb produced')
  report['packages']=[package(x) for x in packages]
 if a.macho:report['macho']=macho(a.macho.read_bytes(),str(a.macho))
 print(json.dumps(report,ensure_ascii=False,indent=2))
except (ValueError,OSError,KeyError,struct.error,subprocess.CalledProcessError) as error:
 p.exit(1,str(error)+'\n')
