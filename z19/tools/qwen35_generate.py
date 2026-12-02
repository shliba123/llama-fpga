#!/usr/bin/env python3
"""Normal board-resident generation: one prompt request, token/status reads only."""
import argparse,json,struct,time,zlib
from pathlib import Path
from inference_network import Connection

PLANS = {
    0x35350402: (1024, (0x51333501,)),
    0x35350403: (1024, (0x51333502, 0x51333503, 0x51333533)),
    0x35350404: (16384, (0x51333563, 0x51333564, 0x51333565)),
    0x35350405: (16384, (0x51333566,)),
}

def prompt_payload(ids, limit, capacity):
    if not isinstance(ids, list) or not ids or any(type(i) != int or not 0 <= i < 248320 for i in ids):
        raise ValueError('Invalid input IDs')
    if limit < 1 or len(ids) + limit - 1 > capacity:
        raise ValueError('Context budget')
    if capacity == 16384:
        # Three bytes hold every vocabulary ID and leave a full 16K prompt within the 64KiB mailbox.
        data = b''.join(token.to_bytes(3, 'little') for token in ids)
        return struct.pack('<III', len(ids), limit, 1) + data + bytes(-len(data) % 4)
    return struct.pack('<III', len(ids), limit, 0) + struct.pack(f'<{len(ids)}I', *ids)

def checked_payload(c,op,data):
 crc,n=c.request(op,0,len(data),data)
 if crc!=zlib.crc32(data) or n!=len(data):raise RuntimeError('Command payload CRC mismatch')
def main():
 from transformers import AutoTokenizer
 p=argparse.ArgumentParser();p.add_argument('--host',default='172.31.209.19');p.add_argument('--model',type=Path,required=True);p.add_argument('--plan-binary',type=Path,required=True);inputs=p.add_mutually_exclusive_group(required=True);inputs.add_argument('--prompt');inputs.add_argument('--input-ids',type=Path,help='Explicit token list');p.add_argument('--max-new-tokens',type=int,default=32);p.add_argument('--output',type=Path,help='Optional timing/result report');p.add_argument('--verbose',action='store_true',help='Show validation progress and JSON');p.add_argument('--expected-ids',help='Optional post-generation acceptance check, not runtime layer diagnostics');p.add_argument('--timeout',type=float);p.add_argument('--thinking',action='store_true',help='Enable the thinking template for a text prompt');a=p.parse_args()
 if a.output and a.output.exists():raise ValueError('Preserve prior result')
 if a.thinking and a.input_ids:p.error('--thinking applies to a text prompt')
 tk=AutoTokenizer.from_pretrained(a.model,local_files_only=True)
 if a.input_ids:ids=json.loads(a.input_ids.read_text())
 else:
  ids=tk.apply_chat_template([dict(role='user',content=a.prompt)],enable_thinking=a.thinking,add_generation_prompt=True,return_tensors="pt")
  if not hasattr(ids,"tolist"):ids=ids["input_ids"]
  ids=ids[0].tolist()
 plan=a.plan_binary.read_bytes()
 if len(plan)<12:raise ValueError('Truncated runtime plan')
 magic,positions,layers=struct.unpack_from('<III',plan)
 if magic not in PLANS or positions!=PLANS[magic][0] or layers!=24:raise ValueError('Unsupported runtime plan')
 payload=prompt_payload(ids,a.max_new_tokens,positions)
 timeout=600 if a.timeout is None and positions==1024 else a.timeout
 c=Connection(a.host)
 try:
  actual_identity,capacity=c.request(0)
  if actual_identity not in PLANS[magic][1] or capacity!=positions:raise RuntimeError('Image and plan context mismatch')
  cap,frequency=c.request(11)
  if cap!=0x51335201 or not frequency:raise RuntimeError('Board runner firmware required')
  checked_payload(c,8,plan)
  started=time.monotonic();checked_payload(c,9,payload);observed=0
  while True:
   flags,count=c.request(10)
   if flags&4:raise RuntimeError(f'Board runner error {flags>>8}; do not reset live DMA')
   if count!=observed:
    if a.verbose:print('GENERATED_TOKENS',count,flush=True)
    observed=count
   if flags&2:break
   if timeout is not None and time.monotonic()-started>timeout:raise TimeoutError('Runner still owns sequence; reconnect to inspect status')
   time.sleep(.02)
  wall=time.monotonic()-started;generated=[];stamps=[];logits=[]
  for i in range(count):
   token,logit=c.request(10,1,i);_,stamp=c.request(10,2,i)
   generated.append(token);stamps.append(stamp/frequency);logits.append(struct.unpack('<f',struct.pack('<I',logit))[0])
  _,total=c.request(10,3)
  result=dict(image_identity=actual_identity,input_ids=ids,generated_ids=generated,text=tk.decode(generated,skip_special_tokens=True),eos=generated[-1]==248044,first_token_seconds=stamps[0],token_timestamps_seconds=stamps,logits=logits,board_seconds=total/frequency,host_seconds=wall,decode_tokens_per_second=(len(stamps)-1)/(stamps[-1]-stamps[0]) if len(stamps)>1 else None,normal_path=True,layer_readback_over_network=False,scope='resident weights; includes board scheduling and PS/PL transfers; excludes model upload')
  result['context_positions']=capacity
  if a.expected_ids:result['expected_match']=generated==json.loads(a.expected_ids)
  if a.output:
   a.output.parent.mkdir(parents=True,exist_ok=True);a.output.write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
  if a.verbose:print(json.dumps(result,ensure_ascii=False),flush=True)
  else:print(result['text'],end='' if result['text'].endswith('\n') else '\n',flush=True)
  if a.expected_ids and not result['expected_match']:raise RuntimeError('Generated tokens differ from expected reference')
  if a.verbose:print('QWEN35_BOARD_GENERATION_PASS',flush=True)
 finally:c.close()
if __name__=='__main__':main()
