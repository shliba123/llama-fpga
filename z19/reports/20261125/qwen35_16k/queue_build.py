"""Submit this isolated build once monkey is reachable. The job only uses build tools."""
from datetime import datetime
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shlex
import subprocess
import time

HERE = Path(__file__).resolve().parent
REMOTE = """
import fcntl, hashlib, io, json, os, subprocess, sys, tarfile, tempfile
from pathlib import Path
digest=sys.argv[1]
payload=sys.stdin.buffer.read()
if hashlib.sha256(payload).hexdigest()!=digest: raise ValueError('Build input hash mismatch')
root=Path.home()/'qwen35_z19_nov20'
run=root/('nov25_qwen35_ctx16k_'+digest[:12])
with (root/('.'+run.name+'.lock')).open('a') as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    if not run.exists():
        with tempfile.TemporaryDirectory(dir=root) as temp:
            stage=Path(temp)/'build'
            stage.mkdir()
            with tarfile.open(fileobj=io.BytesIO(payload),mode='r:gz') as archive:
                for item in archive:
                    path=Path(item.name)
                    if not item.isfile() or path.is_absolute() or '..' in path.parts: raise ValueError(item.name)
                    target=stage/path
                    target.parent.mkdir(parents=True,exist_ok=True)
                    target.write_bytes(archive.extractfile(item).read())
            (stage/'package.sha256').write_text(digest)
            stage.rename(run)
    if (run/'package.sha256').read_text()!=digest:raise ValueError('Conflicting build directory')
    if not (run/'submitted.json').exists():
        with (run/'build.log').open('a') as log:
            worker=subprocess.Popen([sys.executable,'-u','build.py'],cwd=run,
                stdin=subprocess.DEVNULL,stdout=log,stderr=subprocess.STDOUT,start_new_session=True)
        submitted=dict(directory=str(run),pid=worker.pid,package_sha256=digest)
        pending=run/'submitted.tmp'
        pending.write_text(json.dumps(submitted))
        pending.replace(run/'submitted.json')
    print((run/'submitted.json').read_text())
"""


def record(state):
    state['updated_at'] = datetime.now().astimezone().isoformat()
    temp=HERE/'build_queue.tmp'
    temp.write_text(json.dumps(state,ensure_ascii=False,indent=2)+'\n')
    temp.replace(HERE/'build_queue.json')


def main():
    payload=(HERE/'build-inputs.tar.gz').read_bytes()
    digest=hashlib.sha256(payload).hexdigest()
    command='python3 -c '+shlex.quote(REMOTE)+' '+shlex.quote(digest)
    ssh=['ssh','-o','BatchMode=yes','-o','ConnectTimeout=5','-o','ServerAliveInterval=10',
         '-o','ServerAliveCountMax=2','monkey',command]
    base=dict(package_sha256=digest,local_pid=os.getpid(),target='monkey',action='build firmware and bitstream')
    with (HERE/'build_queue.lock').open('a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        attempts=0
        while True:
            attempts+=1
            try:
                response=subprocess.run(ssh,input=payload,capture_output=True,timeout=45)
            except subprocess.TimeoutExpired:
                record(dict(base,state='waiting_for_ssh',attempts=attempts,last_error='SSH timed out'))
            else:
                if response.returncode==0:
                    receipt=json.loads(response.stdout)
                    record(dict(base,state='submitted',attempts=attempts,remote=receipt))
                    return
                retry=response.returncode==255
                record(dict(base,state='waiting_for_ssh' if retry else 'remote_error',attempts=attempts,
                            last_error=response.stderr.decode(errors='replace')[-1000:].strip()))
                if not retry:raise SystemExit(response.returncode)
            time.sleep(60)


if __name__=='__main__':
    main()
