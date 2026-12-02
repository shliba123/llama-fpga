#!/usr/bin/env python3
"""Load pinned weights once; ordinary generation needs no golden fixture."""
import argparse,json,time
from pathlib import Path
from inference_network import Connection,CHUNK
from qwen35_weights import digest
from qwen35_runtime_plan import build_plan

def main():
 p=argparse.ArgumentParser();p.add_argument('--host',default='172.31.209.19');p.add_argument('--weights',type=Path,required=True);p.add_argument('--plan',type=Path,required=True);p.add_argument('--output',type=Path,required=True);p.add_argument('--verify-only',action='store_true');a=p.parse_args()
 if a.output.exists():raise ValueError('Preserve existing load result')
 manifest=json.loads((a.weights/'manifest.json').read_text());plan=json.loads(a.plan.read_text());expected=build_plan(manifest, plan.get('max_tokens',1024))
 for key in ['abi','image_identity','banks','embedding_bases','layers','final_norm']:
  if plan[key]!=expected[key]:raise ValueError('Plan/weight mismatch: '+key)
 for bank in plan['banks']:
  path=a.weights/bank['weight_file']
  if path.stat().st_size!=bank['weight_bytes'] or digest(path)!=bank['weight_sha256']:raise ValueError('Weight integrity')
 if a.verify_only:print('QWEN35_LOAD_PREFLIGHT_PASS no_board_connection=True');return
 if expected['max_tokens']==16384:raise ValueError('The native 16K firmware uses the physical JTAG weight preloader before starting the inference service')
 started=time.monotonic();c=Connection(a.host)
 try:
  actual_identity,capacity=c.request(0)
  compatible=(0x51333502,0x51333503) if plan['image_identity']==0x51333502 else (plan['image_identity'],)
  if capacity!=1024 or actual_identity not in compatible or c.read(0x500000004)!=actual_identity:raise RuntimeError('Wrong image for weight format')
  flags,_=c.request(10)
  if flags&1 or c.read(0x500000000)&1:raise RuntimeError('Runner or DMA active')
  for bank in plan['banks']:
   with (a.weights/bank['weight_file']).open('rb') as f:
    for off in range(0,bank['weight_bytes'],CHUNK):
     c.write(bank['weight_base']+off,f.read(CHUNK))
     if off%(64*CHUNK)==0:print('LOAD_PROGRESS core',bank['core'],'bytes',min(off+CHUNK,bank['weight_bytes']),flush=True)
   for off in range(0,bank['state_bytes'],CHUNK):c.zero(bank['state_base']+off,min(CHUNK,bank['state_bytes']-off))
  result=dict(passed=True,image_identity=actual_identity,manifest_sha256=digest(a.weights/'manifest.json'),plan_sha256=digest(a.plan),banks=plan['banks'],seconds=time.monotonic()-started,crc_verified_each_write=True,scope='weight upload only; inference correctness not established')
  a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(result,indent=2)+'\n');print('QWEN35_WEIGHTS_LOADED_CRC_VERIFIED',flush=True)
 finally:c.close()
if __name__=='__main__':main()
