"""Offline original ABI/GO5/cancellation checks; run with networking disabled."""
from pathlib import Path
import subprocess,tempfile,os,json
import argparse
parser=argparse.ArgumentParser();parser.add_argument('--device',required=True);parser.add_argument('--harness',type=Path,required=True);parser.add_argument('--guest-root',type=Path,required=True);settings=parser.parse_args()
launcher=['xcrun','simctl','spawn',settings.device,str(settings.harness.resolve()),str(settings.guest_root.resolve())]
bridge='/probe/fake-bridge';library='/probe/fake-network.so'
args=launcher+[bridge,library,'/tmp','/tmp'];token='11111111-1111-4111-8111-111111111111'
base='{}\nfixture\n'
def go(bed='hot_plate',mapping='',options='100000',plate='1',name='STL-Viewer-Test',token=token):
 return 'GO5\nfixture.3mf\nconfig.3mf\n'+name+'\n'+plate+'\n[]\n[]\n[]\n'+bed+'\n[]\n'+mapping+'\n'+token+'\n'+options+'\n'
def run(payload,mode=None):
 return subprocess.run(args+(mode and [mode] or []),input=base+payload,text=True,capture_output=True,timeout=25)
count=0
p=subprocess.run(args,input='',text=True,capture_output=True,timeout=25)
assert p.returncode==6 and 'DW_READY' not in p.stdout and 'DW_STAGE' not in p.stdout
count+=1
for bed,mapping in [('hot_plate',''),('textured_plate','[1,19,16,-1]'),('supertack_plate','')]:
 p=run(go(bed,mapping));assert p.returncode==0,p.stdout;assert 'DW_READY_V5' in p.stdout and 'DW_RESULT 0' in p.stdout and 'DW_STAGE 1 50' in p.stdout;assert 'private' not in p.stdout;count+=1
for payload,expected in [(go(options='bad'),18),(go(plate='0'),18),(go(plate='1001'),18),(go(name='bad\tname'),11),(go(mapping='[65536]'),16),(go(mapping='[-2]'),16),(go(bed='unknown'),11),(go(token='bad'),17),('GO4\n',10),('',10)]:
 p=run(payload);assert p.returncode==expected,(p.returncode,expected,p.stdout);assert 'DW_STAGE' not in p.stdout;count+=1
p=run(go(),mode='--check');assert p.returncode==0 and 'DW_READY\n' in p.stdout and 'DW_STAGE' not in p.stdout;count+=1
query='QUERY_NOZZLES\n731\n{"calibration":0,"ams_mapping":[65535]}\n'
p=run(query+go());assert p.returncode==0 and 'DW_NOZZLE_REPLY_HEX' in p.stdout and 'DW_RESULT 0' in p.stdout;count+=1
p=run(query+go(),mode='--nozzle-map');assert p.returncode==0 and 'DW_NOZZLE_REPLY_HEX' in p.stdout and 'DW_STAGE' not in p.stdout;count+=1
for body in ['{"command":"project_file"}','{"print":{"command":"stop"}}','{"calibration":0},{}','{"\\u0063ommand":"project_file"}','{"calibration":[0}}']:
 p=run('QUERY_NOZZLES\n731\n'+body+'\n'+go());assert p.returncode==13 and 'DW_STAGE' not in p.stdout;count+=1
p=subprocess.run(launcher+[bridge,'--capabilities'],capture_output=True,text=True,check=True);assert 'protocol=5' in p.stdout and 'transfer_cancel=1' in p.stdout;count+=1
for cancel_token,cancelled in [(token,True),('22222222-2222-4222-8222-222222222222',False)]:
 p=subprocess.Popen(args,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,bufsize=1,env={**os.environ,'DW_FAKE_TRANSFER_MODE':'upload'})
 p.stdin.write(base+go(name="FakeCancelUpload"));p.stdin.flush()
 while True:
  line=p.stdout.readline()
  if not line:raise AssertionError('Bridge ended before fake transfer')
  if line.startswith('DW_STAGE 1'):break
 p.stdin.write('CANCEL '+cancel_token+'\n');p.stdin.flush();output,errors=p.communicate(timeout=25)
 assert p.returncode==(12 if cancelled else 0),(p.returncode,output)
 assert ('DW_CANCEL_OBSERVED' in output)==cancelled;assert 'private' not in output;count+=1
print(json.dumps({'offlineProtocolCases':count,'passed':True,'network':'disabled','physicalCommands':False}))
