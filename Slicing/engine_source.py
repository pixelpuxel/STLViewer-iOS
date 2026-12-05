"""Verify the public Bambu source revision without changing another checkout."""
from pathlib import Path
import os,subprocess
REVISION='23a33758933e712c6041e1f8f135f7d6b50004aa'
def upstream_source(root):
    path=Path(os.environ.get('STLVIEWER_BAMBU_SOURCE',str(root.parent/'BambuStudio')))
    actual=subprocess.check_output(['git','-C',str(path),'rev-parse','HEAD'],text=True).strip()
    if actual!=REVISION:raise RuntimeError('Use a separate BambuStudio checkout pinned to '+REVISION+' (STLVIEWER_BAMBU_SOURCE). Existing checkouts are never changed automatically.')
    if subprocess.check_output(['git','-C',str(path),'status','--porcelain','--untracked-files=no'],text=True).strip():
        raise RuntimeError('The pinned BambuStudio source has local changes; preserve them and use a separate clean checkout.')
    return path
