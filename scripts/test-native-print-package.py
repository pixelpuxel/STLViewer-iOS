"""Exercise the real iOS Simulator engine without launchd/UI services.

No account, network module or physical printer is used. The optional DruckWerk
argument validates the actual emitted package against its existing parser.
"""
from pathlib import Path
import argparse, datetime, hashlib, json, subprocess, sys, uuid, struct, atexit, zipfile

root=Path(__file__).resolve().parents[1]
parser=argparse.ArgumentParser()
parser.add_argument('--device',required=True,help='An existing iOS Simulator UUID; it need not be booted.')
parser.add_argument('--druckwerk-worker',type=Path)
parser.add_argument('--private-corpus-dir',type=Path,help='Optional local private QA files; never copied to the repository.')
args=parser.parse_args()
output=root/'build/native-package-smoke'
output.mkdir(parents=True,exist_ok=True)
run=output/'runs'/(datetime.datetime.now().strftime('%Y%m%d-%H%M%S')+'-'+uuid.uuid4().hex[:8])
run.mkdir(parents=True)

def command(argv,**kwargs):
    return subprocess.run([str(x) for x in argv],cwd=root,check=True,**kwargs)

sdk=command(['xcrun','--sdk','iphonesimulator','--show-sdk-path'],capture_output=True,text=True).stdout.strip()
command(['xcrun','clang','-target','arm64-apple-ios17.0-simulator','-isysroot',sdk,'-I','Slicing/Core','-c','scripts/NativeSliceSmoke.c','-o',output/'main.o'])
command(['xcrun','clang++','-target','arm64-apple-ios17.0-simulator','-isysroot',sdk,output/'main.o','Slicing/Artifacts/iphonesimulator/libSTLViewerBambu.a','-lz','-liconv','-framework','Foundation','-framework','ModelIO','-framework','CoreText','-framework','Accelerate','-o',output/'native-slice'])
files=['Archive','Model','GCode','ThreeMF','PaintSelector','SharedImport','OBJReader','ImportFileName','BambuPrintPackage','BambuTransportBuilder','SlicingMesh','ViewerStore']
command(['xcrun','swiftc','-O','-import-objc-header','STLViewer/Bridge.h','-lz',*[f'STLViewer/{name}.swift' for name in files],'scripts/VerifyNativePrintPackage.swift','-o',output/'verify'])

# One native process also tests repeated slicing in the same engine, and avoids
# reloading the Simulator's large dyld cache separately for every tiny model.
engine_errors=(run/'engine-errors.log').open('wb')
engine=subprocess.Popen(['xcrun','simctl','spawn','--standalone',args.device,str(output/'native-slice'),'--worker'],cwd=root,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=engine_errors)
def close_engine():
    if engine.poll() is None:
        try:engine.stdin.close();engine.wait(timeout=30)
        except (BrokenPipeError,subprocess.TimeoutExpired):engine.terminate();engine.wait(timeout=10)
    engine_errors.close()
atexit.register(close_engine)
def slice_native(source,profile,plate,code,directory,overrides,cancel=False):
    fields=[source,profiles/(profile+'.json') if profile else '',plate,code,directory,'Textured PEI Plate',json.dumps(overrides),int(cancel)]
    for field in fields:
        data=str(field).encode('utf-8');engine.stdin.write(struct.pack('<I',len(data))+data)
    engine.stdin.flush()
    def read_exact(count):
        result=b''
        while len(result)<count:
            data=engine.stdout.read(count-len(result))
            if not data:raise RuntimeError('Native worker ended before completing a job; see engine-errors.log')
            result+=data
        return result
    status,length=struct.unpack('<II',read_exact(8))
    if length>1024*1024:raise RuntimeError('Invalid native worker result length')
    data=read_exact(length).decode('utf-8')
    if status==0:return status,json.loads(data)
    return status,data

druckwerk=None
if args.druckwerk_worker:
    sys.path.insert(0,str(args.druckwerk_worker.resolve()))
    import dispatch_settings as druckwerk

fixtures=root/'STLViewerTests/SlicingFixtures'
profiles=root/'STLViewer/SlicingProfiles'
x1='bambu-lab-x1-carbon-0-4-nozzle'
cases=[('STL','STL-Slicing-Test.stl',x1,0,{}),
       ('OBJ','OBJ-Slicing-Test.obj',x1,0,{}),
       ('OBJ-ZIP','OBJ-Slicing-Test.zip',x1,0,{}),
       ('3MF','Slicing-Test.3mf',x1,0,{}),
       *[(model,'Slicing-Test.3mf',f'bambu-lab-{model.lower()}-0-4-nozzle',0,{}) for model in ['H2C','H2D','X2D']],
       ('Zweite-Platte','Mehrplatten-Slicing-Test.3mf','',1,{}),
       ('Stuetzen','Stuetzen-Slicing-Test.3mf','',0,{}),
       ('Feine-Schichten','STL-Slicing-Test.stl',x1,0,{'layer_height':'0.1'})]
private_expectations={}
if args.private_corpus_dir:
    for label,filename in [('Privates-Projekt','Private-QA-Bambu-Projekt.3mf'),('Privates-geslictes-Projekt','Private-QA-Bambu-Gesliced.3mf')]:
        source=(args.private_corpus_dir/filename).resolve()
        with zipfile.ZipFile(source) as archive:settings=json.loads(archive.read('Metadata/project_settings.config'))
        count=len(settings['filament_diameter'])
        assert count>1 and len(settings['nozzle_diameter'])==1,'This regression needs multiple filaments on a single nozzle.'
        retractions=[round(0.4+index*0.1,2) for index in range(count)]
        private_expectations[label]={'printer':settings['printer_model'],'retractions':retractions}
        cases.append((label,source,'',0,{'retraction_length':','.join(map(str,retractions))}))
results=[]
for name,filename,profile,plate,overrides in cases:
    directory=run/name;directory.mkdir()
    source=fixtures/filename;before=hashlib.sha256(source.read_bytes()).hexdigest()
    prepared=command([output/'verify','--prepare-mesh',source,directory/'input'],capture_output=True,text=True).stdout.strip()
    code=directory/'Druckplatte.gcode'
    status,native=slice_native(prepared,profile,plate,code,directory,overrides)
    assert status==0,(name,native)
    (directory/'engine-result.json').write_text(json.dumps(native,indent=2)+'\n')
    machine=private_expectations[name]['printer'] if name in private_expectations else 'Bambu Lab '+name if name in ['H2C','H2D','X2D'] else 'Bambu Lab X1 Carbon'
    report=json.loads(command([output/'verify',code,native['package'],machine,native['configuration']],capture_output=True,text=True).stdout)
    report['case']=name
    if druckwerk and name!='X2D':
        metadata=druckwerk.slice_settings(native['package'],1)
        assert metadata['machineModel']==machine
        report['druckwerkMetadataVerified']=True
        report['requiresNozzleMapping']=metadata.get('requiresNozzleMapping',False)
    assert before==hashlib.sha256(source.read_bytes()).hexdigest(),'Original file was changed'
    if name in private_expectations:
        with zipfile.ZipFile(native['package']) as archive:settings=json.loads(archive.read('Metadata/project_settings.config'))
        assert list(map(float,settings['retraction_length']))==private_expectations[name]['retractions'],'Distinct material settings were truncated to the physical nozzle count.'
        assert report['filaments']>1,'The actual multicolour project lost its used materials.'
        report['distinctMaterialSettingsPreserved']=True
    if name=='Stuetzen':assert report['supportPaths']>0
    if name=='STL':
        stored=json.loads(command([output/'verify','--verify-store',source,code,native['package'],native['configuration'],directory/'persistence'],capture_output=True,text=True).stdout)
        assert stored['storeVerified'] and stored['rollbackVerified'] and stored['sourceUnchanged']
        report.update(stored)
    results.append(report)
    print(json.dumps(report),flush=True)

by_name={item['case']:item for item in results}
assert by_name['Feine-Schichten']['layers']>by_name['STL']['layers'],'A layer-height override must change actual toolpaths'
for kind,overrides,expected,cancel in [('Invalid-setting',{'layer_height':'-2'},1,False),('Cancelled',{},2,True)]:
    directory=run/kind;directory.mkdir();code=directory/'NotCompleted.gcode'
    status,error=slice_native(fixtures/'STL-Slicing-Test.stl',x1,0,code,directory,overrides,cancel)
    (directory/'result.log').write_text(str(error)+'\n')
    assert status==expected and not code.exists() and not Path(str(code)+'.3mf').exists(),kind
    print(json.dumps({'case':kind,'rejected':True,'completedFile':False}),flush=True)

(run/'verified-results.json').write_text(json.dumps({'packages':results,'invalidSettingRejected':True,'cancellationRejected':True},indent=2)+'\n')
close_engine()
print('NATIVE_PACKAGE_CASES_PASSED='+str(len(cases)+2),flush=True)
print('Evidence: '+str(run.relative_to(root)),flush=True)
