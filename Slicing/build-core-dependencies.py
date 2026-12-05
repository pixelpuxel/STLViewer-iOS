from engine_source import upstream_source
"""Pinned native dependencies from the BambuStudio checkout; builds remain outside the app."""
from pathlib import Path
import concurrent.futures,hashlib,subprocess,urllib.request,tarfile,zipfile,sys,argparse
root=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser();parser.add_argument('--sdk',choices=['iphoneos','iphonesimulator'],default='iphoneos');parser.add_argument('names',nargs='*');args=parser.parse_args()
sdk=args.sdk;suffix='ios' if sdk=='iphoneos' else 'simulator'
cache=root/'build/bambu-dependencies';prefix=root/f'build/bambu-{suffix}-prefix'
cmake=root/'build/slicer-tools/bin/cmake';upstream=upstream_source(root)
# (name, URL, SHA256, extracted folder, CMake options, upstream patches)
jobs=[
('curl','https://github.com/curl/curl/archive/refs/tags/curl-7_75_0.zip','a63ae025bb0a14f119e73250f2c923f4bf89aa93b8d4fafa4a9f5353a96a765a','curl-curl-7_75_0',['-DBUILD_CURL_EXE=OFF','-DBUILD_TESTING=OFF','-DCMAKE_USE_OPENSSL=ON','-DCURL_DISABLE_LDAP=ON','-DCURL_DISABLE_LDAPS=ON','-DCMAKE_USE_LIBSSH2=OFF','-DUSE_NGHTTP2=OFF'],[]),
('png','https://github.com/glennrp/libpng/archive/refs/tags/v1.6.35.zip','3d22d46c566b1761a0e15ea397589b3a5f36ac09b7c785382e6470156c04247f','libpng-1.6.35',['-DPNG_SHARED=OFF','-DPNG_STATIC=ON','-DPNG_PREFIX=prusaslicer_','-DPNG_TESTS=OFF','-DPNG_ARM_NEON=off'],['PNG/PNG.patch','PNG/0002-clang19-macos.patch']),
('cereal','https://github.com/USCiLab/cereal/archive/refs/tags/v1.3.0.zip','71642cb54658e98c8f07a0f0d08bf9766f1c3771496936f6014169d3726d9657','cereal-1.3.0',['-DJUST_INSTALL_CEREAL=ON','-DSKIP_PERFORMANCE_COMPARISON=ON','-DBUILD_TESTS=OFF'],[]),
('nlopt','https://github.com/stevengj/nlopt/archive/v2.5.0.tar.gz','c6dd7a5701fff8ad5ebb45a3dc8e757e61d52658de3918e38bab233e7fd3b4ae','nlopt-2.5.0',['-DNLOPT_PYTHON=OFF','-DNLOPT_OCTAVE=OFF','-DNLOPT_MATLAB=OFF','-DNLOPT_GUILE=OFF','-DNLOPT_SWIG=OFF','-DNLOPT_TESTS=OFF'],[]),
('noise','https://github.com/bambulab/libnoise/archive/refs/tags/v1.0.0.zip','7aae3433e4c841a1b15ddf40dc995b3d32efb154b92b6796888002e275bff859','libnoise-1.0.0',[],[]),
('freetype','https://github.com/freetype/freetype/archive/refs/tags/VER-2-12-1.tar.gz','0e72cae32751598d126cfd4bceda909f646b7231ab8c52e28abb686c20a2bea1','freetype-VER-2-12-1',['-DFT_DISABLE_ZLIB=OFF','-DFT_DISABLE_BZIP2=ON','-DFT_DISABLE_PNG=ON','-DFT_DISABLE_HARFBUZZ=ON','-DFT_DISABLE_BROTLI=ON'],[]),
('assimp','https://github.com/assimp/assimp/archive/refs/tags/v5.4.3.tar.gz','66dfbaee288f2bc43172440a55d0235dfc7bf885dda6435c038e8000e79582cb','assimp-5.4.3',['-DASSIMP_BUILD_TESTS=OFF','-DASSIMP_BUILD_SAMPLES=OFF','-DASSIMP_BUILD_ASSIMP_TOOLS=OFF','-DASSIMP_INSTALL_PDB=OFF','-DASSIMP_NO_EXPORT=ON','-DASSIMP_BUILD_ALL_IMPORTERS_BY_DEFAULT=OFF','-DASSIMP_BUILD_GLTF_IMPORTER=ON','-DASSIMP_BUILD_OBJ_IMPORTER=ON','-DASSIMP_BUILD_FBX_IMPORTER=ON','-DASSIMP_BUILD_ZLIB=OFF','-DASSIMP_WARNINGS_AS_ERRORS=OFF'],['Assimp/0001-FBX-fix-negative-TypedIndex-OOB.patch','Assimp/0002-glTF1-fix-index-accessor-type-confusion-OOB.patch']),
('opencv','https://github.com/opencv/opencv/archive/refs/tags/4.6.0.tar.gz','1ec1cba65f9f20fe5a41fda1586e01c70ea0c9a6d7b67c9e13edf0cfe2239277','opencv-4.6.0',['-DBUILD_LIST=core,imgcodecs,imgproc,world','-DBUILD_opencv_world=ON','-DBUILD_TESTS=OFF','-DBUILD_PERF_TESTS=OFF','-DBUILD_EXAMPLES=OFF','-DBUILD_opencv_apps=OFF','-DBUILD_JAVA=OFF','-DBUILD_opencv_python2=OFF','-DBUILD_opencv_python3=OFF','-DWITH_IPP=OFF','-DWITH_QUIRC=OFF','-DWITH_ADE=OFF','-DWITH_OPENCL=OFF','-DWITH_ITT=OFF','-DWITH_FFMPEG=OFF','-DWITH_GSTREAMER=OFF','-DWITH_AVFOUNDATION=OFF','-DWITH_OPENEXR=OFF','-DWITH_OPENJPEG=OFF','-DWITH_WEBP=OFF','-DWITH_JASPER=OFF','-DWITH_PNG=ON','-DBUILD_PNG=OFF','-DBUILD_opencv_objc=OFF','-DBUILD_opencv_objc_bindings_generator=OFF','-DBUILD_opencv_highgui=OFF','-DWITH_JPEG=OFF','-DWITH_TIFF=OFF','-DWITH_PROTOBUF=OFF','-DBUILD_ZLIB=OFF','-DOPENCV_DISABLE_FILESYSTEM_SUPPORT=OFF'],['OpenCV/0001-OpenCV-fix.patch','OpenCV/0002-clang19-macos.patch']),
('occt','https://github.com/Open-Cascade-SAS/OCCT/archive/refs/tags/V7_6_0.zip','28334f0e98f1b1629799783e9b4d21e05349d89e695809d7e6dfa45ea43e1dbc','OCCT-7_6_0',['-DBUILD_LIBRARY_TYPE=Static','-DUSE_TK=OFF','-DUSE_TBB=OFF','-DUSE_FREETYPE=OFF','-DUSE_FFMPEG=OFF','-DUSE_VTK=OFF','-DBUILD_DOC_Overview=OFF','-DBUILD_MODULE_Draw=OFF','-DBUILD_MODULE_Visualization=OFF'],['OCCT/0001-OCCT-fix.patch']),
]

def run(job):
 name,url,digest,folder,options,patches=job
 logpath=root/f'build/bambu-{name}-{suffix}.log'
 try:
  with logpath.open('w') as log:
   archive=cache/(name+('.zip' if url.endswith('.zip') else '.tar.gz'))
   if not archive.exists():urllib.request.urlretrieve(url,archive)
   assert hashlib.sha256(archive.read_bytes()).hexdigest()==digest,'SHA-256 mismatch'
   src=cache/folder
   if not src.exists():
    if url.endswith('.zip'):
     with zipfile.ZipFile(archive) as a:a.extractall(cache)
    else:
     with tarfile.open(archive) as a:a.extractall(cache)
   for patch in patches:
    marker=src/('.stlviewer-'+Path(patch).name)
    if not marker.exists():
     with (upstream/'deps'/patch).open('rb') as f:subprocess.run(['patch','-p1','--forward'],cwd=src,stdin=f,stdout=log,stderr=log,check=True)
     marker.touch()
   if name=='opencv':
    p=src/'modules/world/CMakeLists.txt'
    p.write_text(p.read_text().replace('if(APPLE)', 'if(APPLE AND COMMAND ocv_highgui_configure_target)'))
   build=root/f'build/bambu-{name}-{suffix}' 
   command=[str(cmake),'-S',str(src),'-B',str(build),'-G','Unix Makefiles',
     f'-DCMAKE_TOOLCHAIN_FILE={root}/Slicing/iOS.cmake',f'-DCMAKE_OSX_SYSROOT={sdk}',
     f'-DCMAKE_INSTALL_PREFIX={prefix}',f'-DCMAKE_PREFIX_PATH={prefix}',f'-DCMAKE_FIND_ROOT_PATH={prefix}',
     f'-DOPENSSL_ROOT_DIR={prefix}','-DCMAKE_BUILD_TYPE=Release','-DBUILD_SHARED_LIBS=OFF',*options]
   subprocess.run(command,stdout=log,stderr=log,check=True)
   subprocess.run([str(cmake),'--build',str(build),'--target','install','--parallel','2'],stdout=log,stderr=log,check=True)
  return name,True
 except Exception as e:
  print(f'{name}: failed ({e}); see {logpath.name}',flush=True)
  return name,False
selected=[j for j in jobs if (not args.names and j[0] not in ['curl','occt']) or j[0] in args.names]
with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
 results=list(pool.map(run,selected))
for name,ok in results:print(f'{name}: {"built" if ok else "FAILED"}',flush=True)
if not all(ok for _,ok in results):sys.exit(1)
