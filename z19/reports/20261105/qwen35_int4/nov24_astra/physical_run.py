import time,sys,subprocess
from pathlib import Path
p=Path(__file__).resolve().parent
end=time.monotonic()+1200
while not (p/'board_base/complete.json').is_file():
    state=(p/'base_thinking.log').read_text(errors='replace')
    if 'Traceback (most recent call last)' in state or time.monotonic()>end:
        raise RuntimeError('Baseline thinking run did not finish')
    time.sleep(2)
for program,arg in [('deploy.py','apply'),('experiment.py','edited')]:
    subprocess.run([sys.executable,'-u',str(p/program),arg],cwd=p,check=True)
print('ALL_BOARD_RUNS_COMPLETE',flush=True)
