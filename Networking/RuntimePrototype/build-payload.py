#!/usr/bin/env python3
"""Stage whitelisted, unmodified private runtime assets. No account is copied."""
from pathlib import Path
import argparse,hashlib,json,shutil,os
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--guest-root',type=Path,required=True);a=p.parse_args();os.umask(0o077)
root=Path(__file__).resolve().parents[2];guest=a.guest_root.resolve();target=root/'build/RuntimePayload';target.mkdir(parents=True,exist_ok=True)
files={'lib64/ld-linux-x86-64.so.2':'lib64/ld-linux-x86-64.so.2',
       'probe/libbambu_networking.so':'runtime/libbambu_networking.so',
       'probe/cloud-bridge-v5':'runtime/cloud-bridge',
       'cert/slicer_base64.cer':'runtime/cert/slicer_base64.cer',
       'etc/ssl/certs/ca-certificates.crt':'etc/ssl/certs/ca-certificates.crt'}
for name in ['libc.so.6','libdl.so.2','libgcc_s.so.1','libm.so.6','libpthread.so.0','libstdc++.so.6','libnss_stlviewer.so.2']:
 files['usr/lib/x86_64-linux-gnu/'+name]='usr/lib/x86_64-linux-gnu/'+name
hashes={}
for source,dest in files.items():
 data=(guest/source).read_bytes()
 if source.endswith('.crt') or source.endswith('.cer'):assert b'PRIVATE KEY' not in data
 path=target/dest;path.parent.mkdir(parents=True,exist_ok=True);path.write_bytes(data);hashes[dest]=hashlib.sha256(data).hexdigest()
p=target/'etc/nsswitch.conf';p.write_text('hosts: files stlviewer\n');hashes['etc/nsswitch.conf']=hashlib.sha256(p.read_bytes()).hexdigest()
allowed=set(hashes)|{'manifest.json'}
actual={str(path.relative_to(target)) for path in target.rglob('*') if path.is_file()}
if actual-allowed:raise SystemExit('Unexpected files in RuntimePayload; nothing extra may be bundled')
(target/'manifest.json').write_text(json.dumps({'version':1,'moduleVersion':'02.08.02.54','protocol':5,'files':hashes},indent=2)+'\n')
print('PRIVATE_PAYLOAD_FILES='+str(len(hashes)))
