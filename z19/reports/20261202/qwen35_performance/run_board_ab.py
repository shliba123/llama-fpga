"""Run the two measured changes on one Z19 and restore the original after comparison."""
import argparse
import fcntl
import json
from pathlib import Path
import subprocess
import sys
import time

from board_ab import save
from sample_firmware import run_calibration

HERE = Path(__file__).resolve().parent


def run(kv, state, resume):
    work = kv / 'physical_ab'
    markers = work / 'completed_steps.json'
    completed = json.loads(markers.read_text()) if markers.exists() else []

    def record(stage, **extra):
        save(work/'workflow.json', dict(stage=stage, time=time.strftime('%Y-%m-%dT%H:%M:%S%z'), **extra))
        print(time.strftime('%H:%M:%S'), stage, flush=True)

    def board(build, action, *options):
        if action in completed:
            return
        record(action)
        with (work / (action+'.stdout')).open('a') as log:
            subprocess.run([sys.executable, '-u', HERE/'board_ab.py', build, action,
                            '--session', work, *options], cwd=HERE, stdout=log, stderr=subprocess.STDOUT, check=True)
        completed.append(action)
        save(markers, completed)

    def built(build, stage):
        record(stage)
        while not (build/'build_complete.json').is_file():
            time.sleep(30)

    with (work/'workflow.lock').open('a') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        try:
            if not (work/'weights_ready').exists():
                board(kv, 'resume-weights' if resume else 'prepare')
            board(kv, 'original')
            if not (kv/'build_complete.json').exists() and not (work/'sampling/summary.json').exists():
                record('sampling_original')
                try:
                    with (work/'physical.lock').open('a') as sampling:
                        fcntl.flock(sampling, fcntl.LOCK_EX | fcntl.LOCK_NB)
                        run_calibration(work)
                except (RuntimeError, subprocess.SubprocessError, OSError, AssertionError) as e:
                    save(work/'sampling_error.json', dict(error=str(e)))
            built(kv, 'waiting_for_kv_bitstream')
            board(kv, 'candidate')
            board(kv, 'restore')
            built(state, 'waiting_for_state_bitstream')
            board(state, 'state', '--full16k')
            board(state, 'restore-state')
            record('complete')
        except Exception as e:
            record('failed', error=str(e))
            raise


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('kv', type=Path)
    parser.add_argument('state', type=Path)
    parser.add_argument('--resume-weights', action='store_true')
    args = parser.parse_args()
    run(args.kv.resolve(), args.state.resolve(), args.resume_weights)
