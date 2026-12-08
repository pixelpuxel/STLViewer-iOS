#!/usr/bin/env python3
"""Link-only compatibility check for Bambu's original agent ABI; never executes it."""
from pathlib import Path
import argparse,json,subprocess,tempfile
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--library',type=Path,required=True)
p.add_argument('--output',type=Path,required=True)
a=p.parse_args();a.output.mkdir(parents=True,exist_ok=True)
if not a.library.is_file():raise SystemExit('Network library file is missing.')
report={}
with tempfile.TemporaryDirectory(prefix='stlviewer-network-link-') as tmp:
 source=Path(tmp)/'probe.cpp'
 source.write_text('#include <string>\nextern "C" void *bambu_network_create_agent(std::string);\nint main(){return bambu_network_create_agent(std::string("link-probe"))==nullptr;}\n')
 for sdk,target in [('iphoneos','arm64-apple-ios17.0'),('iphonesimulator','arm64-apple-ios17.0-simulator')]:
  sdkroot=subprocess.check_output(['xcrun','--sdk',sdk,'--show-sdk-path'],text=True).strip()
  result=subprocess.run(['xcrun','--sdk',sdk,'clang++','-target',target,'-isysroot',sdkroot,str(source),str(a.library.resolve()),'-o',str(Path(tmp)/sdk)],capture_output=True,text=True)
  log=result.stderr.replace(str(a.library.resolve()),'<network-library>').replace(str(Path.home()),'~').replace(tmp,'<temporary-probe>')
  (a.output/(sdk+'.log')).write_text(log)
  report[sdk]={'linkCompatible':result.returncode==0,'executed':False,'platformMismatch':"built for 'macOS'" in result.stderr or 'built for macOS' in result.stderr}
(a.output/'result.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(report,indent=2))
raise SystemExit(0 if all(r['linkCompatible'] for r in report.values()) else 2)
