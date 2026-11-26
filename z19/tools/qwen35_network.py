#!/usr/bin/env python3
"""Original FP32 Qwen3.5 board bring-up using the dedicated host ABI.

Requires a timing-closed QwenPlatform image and qwen35_network_loader. It cannot
use the old 0.6B register map. This diagnostic host transfers intermediates via
PS Ethernet; its end-to-end time is not accelerator throughput.
"""
import argparse, hashlib, json, math, mmap, struct, time, zlib
from pathlib import Path
from inference_network import Connection, CHUNK

CSR=0x500000000
class Host:
 def __init__(self,connection,batch=False):
  self.c=connection;self.batch=batch;self.pending=[]
  if batch and self.c.request(7)!=(0x51334201,CHUNK):raise RuntimeError('Batch firmware capability required')
 def flush(self):
  if not self.pending:return
  data=struct.pack('<'+'I'*len(self.pending),*self.pending)
  crc,count=self.c.request(6,0,len(data),data)
  if count!=len(data) or crc!=zlib.crc32(data):raise RuntimeError('Configuration batch CRC mismatch')
  self.pending.clear()
 def identity(self):
  if self.c.request(0)!=(0x51333501,1024):raise RuntimeError('Dedicated Qwen3.5 image/loader ABI required')
  if self.c.read(CSR+4)!=0x51333501:raise RuntimeError('Hardware ABI mismatch')
 def write(self,offset,value):
  if self.batch and offset:
   if len(self.pending)*4+8>CHUNK:self.flush()
   self.pending.extend((offset,int(value)))
  else:
   self.flush();self.c.csr_write(CSR+offset,int(value))
 def read(self,offset):
  self.flush();return self.c.read(CSR+offset)
 def stream(self,kind,index,value):self.write(0x10,index);self.write(0x20+4*kind,value)
 def base(self,slot,core,address):self.write(0x110+slot*16+core*8,address&0xffffffff);self.write(0x114+slot*16+core*8,address>>32)
 def execute(self,timeout=300):
  if self.read(0)&9!=8:raise RuntimeError('Engine not idle/ready')
  self.write(0,1);deadline=time.monotonic()+timeout
  while True:
   status=self.read(0)
   if status&2:
    if status&4:raise RuntimeError('Engine error: sequence state invalid; reload required')
    return
   if time.monotonic()>deadline:raise TimeoutError('Engine command timed out; do not reset live DMA')
   time.sleep(.01)

def continuation_start(gold, previous, result):
 magic,tokens,vocab,next_token=previous[:4]
 if magic!=0x35350001 or vocab!=gold[2] or gold[1]!=tokens+1:raise ValueError('Continuation fixture geometry')
 if not result.get('passed') or not result.get('hardware_validated') or result.get('input_tokens')!=tokens or result.get('token')!=next_token:raise ValueError('Prior board result mismatch')
 if tuple(gold[4:4+tokens])!=tuple(previous[4:4+tokens]) or gold[4+tokens]!=next_token:raise ValueError('Continuation must consume actual previous prediction')
 return tokens

def floats(words):return struct.unpack('<'+'f'*len(words),struct.pack('<'+'I'*len(words),*words))
def main():
 p=argparse.ArgumentParser();p.add_argument('--host',default='172.31.209.19');p.add_argument('--plan',type=Path,required=True);p.add_argument('--weights',type=Path,required=True);p.add_argument('--golden',type=Path,required=True);p.add_argument('--output',type=Path,required=True);p.add_argument('--resume-fixture',type=Path);p.add_argument('--resume-result',type=Path);p.add_argument('--verify-only',action='store_true');p.add_argument('--batch',action='store_true',help='Use verified config-batch firmware; computation still starts separately');p.add_argument('--load',action='store_true',help='Load verified weights and clear state arenas after ABI check');a=p.parse_args()
 if a.output.exists():raise ValueError('Preserve previous results')
 if bool(a.resume_fixture)!=bool(a.resume_result) or (a.resume_fixture and a.load):raise ValueError('Continuation needs both prior fixture/result and resident state')
 plan=json.loads(a.plan.read_text());manifest=json.loads((a.weights/'manifest.json').read_text())
 if plan['abi']!='qwen35_decoder_pair_runtime_v1' or manifest['abi']!='qwen35_exact_fp32_reference_v2':raise ValueError('Runtime/weight ABI')
 if plan['revision']!='2fc06364715b967f1860aea9cf38778875588b17' or manifest['revision']!=plan['revision']:raise ValueError('Original snapshot required')
 files=[];maps=[]
 for b in plan['banks']:
  path=a.weights/b['weight_file'];f=path.open('rb');hasher=hashlib.sha256()
  for chunk in iter(lambda:f.read(8<<20),b''):hasher.update(chunk)
  digest=hasher.hexdigest()
  if path.stat().st_size!=b['weight_bytes'] or digest!=b['weight_sha256']:raise ValueError('Weight integrity')
  files.append(f);maps.append(mmap.mmap(f.fileno(),0,access=mmap.ACCESS_READ))
 raw=a.golden.read_bytes();gold=struct.unpack('<'+'I'*(len(raw)//4),raw);magic,tokens,vocab,expected_token=gold[:4]
 if magic!=0x35350001 or not 1<=tokens<=1024 or vocab!=248320:raise ValueError('Golden fixture')
 initial=4+tokens;rope=initial+tokens*1024;expected=rope+tokens*128
 if len(gold)!=expected+tokens*24*1024+vocab:raise ValueError('Golden size')
 start_token=0;prior_result=None
 if a.resume_fixture:
  prev_raw=a.resume_fixture.read_bytes();previous=struct.unpack('<'+'I'*(len(prev_raw)//4),prev_raw);prior_result=json.loads(a.resume_result.read_text());start_token=continuation_start(gold,previous,prior_result)
 def words(address,count):
  for b,mm in zip(plan['banks'],maps):
   off=address-b['weight_base']
   if 0<=off and off+count*4<=b['weight_bytes']:return struct.unpack_from('<'+'I'*count,mm,off)
  raise ValueError('Unmapped weight address')
 if a.verify_only:
  for t in range(tokens):
   token=gold[4+t]
   if not 0<=token<vocab:raise ValueError('Input token outside vocabulary')
   if words(plan['embedding_bases'][token//124160]+token%124160*4096,1024)!=gold[initial+t*1024:initial+(t+1)*1024]:raise ValueError('Embedding mismatch')
  for layer in plan['layers']:
   for key in ['input_norm','post_norm']:words(layer[key],1024)
   for core in layer['cores']:
    for par in core['parameters']:words(par['address'],par['words'])
  for mm in maps:mm.close()
  for f in files:f.close()
  print('QWEN35_BOARD_INPUT_PREFLIGHT_PASS no_board_connection=True',flush=True);return
 a.output.mkdir();c=Connection(a.host);h=Host(c,batch=a.batch)
 try:
  h.identity()
  if h.read(0)&1:raise RuntimeError('Engine already active')
  if a.load:
   for b,mm in zip(plan['banks'],maps):
    for off in range(0,b['weight_bytes'],CHUNK):c.write(b['weight_base']+off,mm[off:off+CHUNK])
    for off in range(0,b['state_bytes'],CHUNK):c.zero(b['state_base']+off,min(CHUNK,b['state_bytes']-off))
   print('QWEN35_WEIGHTS_LOADED_CRC_VERIFIED',flush=True)
  else:
   # Never trust prior DDR residency solely from a matching image ID.
   import zlib
   for b,mm in zip(plan['banks'],maps):
    for off in range(0,b['weight_bytes'],CHUNK):
     size=min(CHUNK,b['weight_bytes']-off);crc,count=c.request(2,b['weight_base']+off,size)
     if count!=size or crc!=zlib.crc32(mm[off:off+size]):raise RuntimeError('Resident weights differ; use --load')
  if prior_result is not None:
   if h.read(0)&15!=10 or not h.read(0x100)&1 or h.read(8)!=prior_result['token'] or floats([h.read(12)])[0]!=prior_result['logit']:raise RuntimeError('Current hardware does not match prior completed output head')
   print('QWEN35_CONTINUE_FROM_VALIDATED_HEAD',start_token,flush=True)
  with (a.output/'layers.jsonl').open('x') as log:
   for t in range(start_token,tokens):
    token=gold[4+t];hidden=words(plan['embedding_bases'][token//124160]+token%124160*4096,1024)
    if tuple(hidden)!=gold[initial+t*1024:initial+(t+1)*1024]:raise ValueError('Embedding oracle differs')
    for layer in plan['layers']:
     started=time.monotonic();full=layer['full_attention'];h.write(0x100,(2 if full else 0)|(4 if t==0 else 0)|(t<<8))
     for core in layer['cores']:
      ci=core['core']
      for slot,base in enumerate(core['bases']):h.base(slot,ci,base)
      for par in core['parameters']:
       for i,w in enumerate(words(par['address'],par['words'])):h.stream(2,(ci<<19)|(par['kind']<<16)|i,w)
      if full:
       for k in range(2):
        for i in range(64):h.stream(2,(ci<<19)|((6+k)<<16)|i,gold[rope+t*128+k*64+i])
     for post,key in enumerate(['input_norm','post_norm']):
      for i,w in enumerate(words(layer[key],1024)):h.stream(1,(post<<10)|i,w)
     for i,w in enumerate(hidden):h.stream(0,i,w)
     h.execute();hidden=[h.read(0x1000+i*4) for i in range(1024)]
     x=floats(hidden);start=expected+(t*24+layer['layer'])*1024;y=floats(gold[start:start+1024]);errs=[abs(a-b) for a,b in zip(x,y)]
     rel=math.sqrt(sum(e*e for e in errs)/max(sum(v*v for v in y),1e-30))
     row=dict(token=t,layer=layer['layer'],max_abs=max(errs),relative_l2=rel,host_seconds=time.monotonic()-started)
     log.write(json.dumps(row)+'\n');log.flush();print(json.dumps(row),flush=True)
     if any(not math.isfinite(v) for v in x) or rel>1e-4 or any(e>2e-4+2e-3*abs(v) for e,v in zip(errs,y)):raise RuntimeError('Board layer differs from original CPU')
  h.write(0x100,1)
  for ci,base in enumerate(plan['embedding_bases']):h.base(0,ci,base)
  for i,w in enumerate(hidden):h.stream(0,i,w)
  for i,w in enumerate(words(plan['final_norm'],1024)):h.stream(3,i,w)
  h.execute();actual_token=h.read(8);logit=floats([h.read(12)])[0];expected_logit=floats([gold[-vocab+expected_token]])[0]
  if actual_token!=expected_token or not math.isfinite(logit) or abs(logit-expected_logit)>2e-4+2e-5*abs(expected_logit):raise RuntimeError('Board final output differs')
  (a.output/'result.json').write_text(json.dumps(dict(passed=True,input_tokens=tokens,processed_tokens=tokens-start_token,token=actual_token,logit=logit,expected_logit=expected_logit,hardware_validated=True,scope='given fixture only; diagnostic host time is not accelerator throughput'),indent=2)+'\n')
  print('QWEN35_BOARD_REFERENCE_PASS',flush=True)
 finally:
  c.close()
  for mm in maps:mm.close()
  for f in files:f.close()
if __name__=='__main__':main()
