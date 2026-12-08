"""Synthetic two-filament overhang with supports; never sent to a printer."""
from pathlib import Path
import subprocess,sys
container=Path(subprocess.check_output(['xcrun','simctl','get_app_container',sys.argv[1],'info.schreiber.stlviewer','data'],text=True).strip())
folder=container/'Documents/Modelle/Colour-QA';folder.mkdir(parents=True,exist_ok=True)
lines=['M83','G90']
for layer in range(1,81):
 z=layer*.2
 lines += [f'G0 X0 Y0 Z{z:.2f}','T0','; FEATURE: Outer wall']
 for x,y in [(20,0),(20,30),(0,30),(0,0)]:lines.append(f'G1 X{x} Y{y} E1')
 if layer>60:
  lines+=['T1','; FEATURE: Outer wall','G0 X20 Y0']
  for x,y in [(40,0),(40,30),(20,30),(20,0)]:lines.append(f'G1 X{x} Y{y} E1')
 else:
  lines+=['T1','; FEATURE: Support']
  for x in range(22,40,2):lines += [f'G0 X{x} Y1',f'G1 Y29 E1']
lines+=['; filament_colour = #FF4050;#3388FF']
(folder/'Farbige-Druckpfade.gcode').write_text('\n'.join(lines)+'\n')
print('Seeded synthetic colour/support preview fixture.')
