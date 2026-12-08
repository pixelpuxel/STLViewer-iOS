#!/usr/bin/env python3
"""Build a clean Linux guest from public sources plus a legitimate original SDK.

Docker is a build tool only. No account data, runtime service or private config
is accepted or copied. The original network binary is verified, never modified.
"""
from pathlib import Path
import argparse,hashlib,json,os,shutil,subprocess,zipfile
MODULE_SHA256='bba49709c8dea14ba70251b43965646c0a5e2cde8fd133c64f764d425691bdf2'
CERT_SHA256='f504dc1c37bc9741b7a95198914e67f3f6f1d917b1e45eaa14b9e84eb7b51ec8'
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--sdk-zip',type=Path,required=True,help='Legitimately obtained original Linux SDK02.08.02.54 archive')
p.add_argument('--certificate',type=Path,required=True,help='Public resources/cert/slicer_base64.cer from pinned BambuStudio')
p.add_argument('--image',default='stlviewer-linux-runtime:ubuntu24')
p.add_argument('--guest-root',type=Path,required=True)
a=p.parse_args();os.umask(0o077)
root=Path(__file__).resolve().parents[2];guest=a.guest_root.resolve()
if guest.exists() and any(guest.iterdir()):raise SystemExit('Guest output must be new or empty')
with zipfile.ZipFile(a.sdk_zip) as archive:
 candidates=[i for i in archive.infolist() if Path(i.filename).name=='libbambu_networking.so']
 if len(candidates)!=1 or candidates[0].file_size>32*1024*1024:raise SystemExit('Unexpected SDK archive')
 module=archive.read(candidates[0])
if hashlib.sha256(module).hexdigest()!=MODULE_SHA256:raise SystemExit('Unexpected original network module SHA256')
certificate=a.certificate.read_bytes()
if hashlib.sha256(certificate).hexdigest()!=CERT_SHA256 or b'PRIVATE KEY' in certificate:raise SystemExit('Unexpected public certificate')
for directory in ['probe','lib64','usr/lib/x86_64-linux-gnu','etc/ssl/certs','cert','licenses','tmp']:(guest/directory).mkdir(parents=True,exist_ok=True)
(guest/'probe/libbambu_networking.so').write_bytes(module);(guest/'cert/slicer_base64.cer').write_bytes(certificate)
script='''set -eu
cp -L /lib64/ld-linux-x86-64.so.2 /out/lib64/ld-linux-x86-64.so.2
for name in libc.so.6 libdl.so.2 libgcc_s.so.1 libm.so.6 libpthread.so.0 libstdc++.so.6; do
 cp -L "/usr/lib/x86_64-linux-gnu/$name" "/out/usr/lib/x86_64-linux-gnu/$name"
done
cp /etc/ssl/certs/ca-certificates.crt /out/etc/ssl/certs/ca-certificates.crt
cp /usr/share/doc/libc6/copyright /out/licenses/Glibc-Notices.txt
cp /usr/share/doc/libgcc-s1/copyright /out/licenses/GCC-Runtime-Notices.txt
g++ -O2 -std=c++17 -pthread /src/Core/CloudBridge.cpp -ldl -o /out/probe/cloud-bridge-v5
gcc -O2 -shared -fPIC /src/RuntimePrototype/GuestResolver.c -Wl,-soname,libnss_stlviewer.so.2 -o /out/usr/lib/x86_64-linux-gnu/libnss_stlviewer.so.2
'''
base=['docker','run','--rm','--platform','linux/amd64','--network','none','--read-only','--tmpfs','/tmp','-v',str(root/'Networking')+':/src:ro','-v',str(guest)+':/out:rw',a.image]
subprocess.run(base+['sh','-c',script],check=True)
versions=subprocess.check_output(['docker','run','--rm','--platform','linux/amd64','--network','none','--read-only',a.image,'dpkg-query','-W','-f=${Package} ${Version} ${source:Package} ${source:Version}\n','libc6','libgcc-s1','libstdc++6'],text=True)
(guest/'provenance.json').write_text(json.dumps({'moduleVersion':'02.08.02.54','originalModuleSHA256':MODULE_SHA256,'publicCertificateSHA256':CERT_SHA256,'linuxPackages':versions.splitlines(),'runtimeNetworkService':False},indent=2)+'\n')
subprocess.run(['python3',str(root/'Networking/RuntimePrototype/build-payload.py'),'--guest-root',str(guest)],check=True)
print('CLEAN_PRIVATE_RUNTIME_PAYLOAD_BUILT=true')
