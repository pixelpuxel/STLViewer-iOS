"""Seed the public synthetic large-expanded archive in an owned QA Simulator."""
from pathlib import Path
import subprocess,shutil,sys,uuid
root=Path(__file__).resolve().parents[1]
container=Path(subprocess.check_output(['xcrun','simctl','get_app_container',sys.argv[1],'info.schreiber.stlviewer','data'],text=True).strip())
folder=container/'Documents/Modelle'/('Large-Archive-QA-'+uuid.uuid4().hex[:8]);folder.mkdir(parents=True)
shutil.copyfile(root/'STLViewerTests/SlicingFixtures/Large-Streaming.3mf',folder/'Grosses-Archiv-Test.3mf')
print('SYNTHETIC_LARGE_ARCHIVE_SEEDED=true')
