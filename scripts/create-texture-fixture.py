"""Create an original, asymmetric four-color OBJ/MTL/PNG ZIP for UI verification."""
from pathlib import Path
import struct
import zlib
import zipfile
root=Path(__file__).resolve().parents[1]
def chunk(kind,data):
    return struct.pack('>I',len(data))+kind+data+struct.pack('>I',zlib.crc32(kind+data)&0xffffffff)
raw=bytearray()
for y in range(64):
    raw.append(0)
    for x in range(64):
        raw.extend(((255,30,30) if x<32 else (30,255,30)) if y<32 else ((30,30,255) if x<32 else (255,255,30)))
png=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',64,64,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(raw))+chunk(b'IEND',b'')
obj='mtllib ../Materials/Checker.mtl\nv -20 -20 0\nv 20 -20 0\nv 20 20 0\nv -20 20 0\nvt 0 0\nvt 1 0\nvt 1 1\nvt 0 1\nusemtl checker\nf 1/1 2/2 3/3 4/4\n'
mtl='newmtl checker\nKd 1 1 1\nmap_Kd "../Textures/Checker colors.png"\n'
path=root/'build/Textur-Test.zip'
with zipfile.ZipFile(path,'w',compression=zipfile.ZIP_DEFLATED) as z:
    z.writestr('Textur-Test/Models/model.obj',obj)
    z.writestr('Textur-Test/Materials/Checker.mtl',mtl)
    z.writestr('Textur-Test/Textures/Checker colors.png',png)
print(path)
