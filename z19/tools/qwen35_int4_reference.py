#!/usr/bin/env python3
"""Qualify original Qwen3.5 signed group128 W4 with optional block A16."""
import argparse,json,time
from pathlib import Path
import torch
from qwen35_reference import (PROMPTS, REVISION, greedy_decode, load_text_model,
                              prompt_ids, sha256, verify_snapshot)
from qwen35_int4 import (dequantize_weight, quantize_weight, read_matrix,
                         register_activation16, text_matrices, unpack_nibbles)

def main():
 p=argparse.ArgumentParser();p.add_argument('--snapshot',type=Path,required=True);p.add_argument('--output',type=Path,required=True);p.add_argument('--quantized',type=Path);p.add_argument('--activation16',action='store_true');p.add_argument('--weight-group',type=int,choices=[32,64,128],default=128);p.add_argument('--max-new-tokens',type=int,default=32);a=p.parse_args()
 if a.output.exists():raise ValueError('Preserve previous results')
 pin = verify_snapshot(a.snapshot, revision=REVISION)
 torch.set_num_threads(8)
 model, tk = load_text_model(a.snapshot/'model', torch.float32)
 result=dict(model=pin['model'],revision=pin['revision'],weight_quantization=f'signed4_group{a.weight_group}_symmetric_RNE',activation_quantization='block_signed16_power2_RNE' if a.activation16 else 'FP32',hardware_validated=False,completed=False,matrices=[],cases=[])
 a.output.mkdir(parents=True)
 quantized={}
 if a.quantized:
  manifest=json.loads((a.quantized/'manifest.json').read_text());assert manifest['completed'] and manifest['revision']==pin['revision']
  quantized={m['name']:m for m in manifest['matrices']}
  result['weight_quantization']=manifest['algorithm'];result['quantized_manifest_sha256']=sha256(a.quantized/'manifest.json')
 with torch.no_grad():
  for name, w in text_matrices(model):
   if a.quantized:
    data = read_matrix(a.quantized, quantized[name], w.shape)
    q=unpack_nibbles(data['packed']).reshape(w.shape[0],-1,data['group']);scale=data['scale']
   else:q,scale=quantize_weight(w,a.weight_group)
   reconstructed=dequantize_weight(q,scale)
   diff=(reconstructed-w).double();rel=float(torch.linalg.vector_norm(diff)/torch.linalg.vector_norm(w.double()))
   result['matrices'].append(dict(name=name,shape=list(w.shape),relative_l2=rel,nonzero_scale_min=float(scale[scale>0].min()) if (scale>0).any() else 0))
   w.copy_(reconstructed);del q,scale,reconstructed,diff
   print('INT4_WEIGHT',name,rel,flush=True)
 if a.activation16:
  register_activation16(model)
 eos=model.generation_config.eos_token_id;eos=set(eos if isinstance(eos,list) else [eos])
 for name, prompt in PROMPTS:
  ids = prompt_ids(tk, prompt)
  started = time.monotonic()
  generated, _ = greedy_decode(model, ids, a.max_new_tokens, eos)
  text=tk.decode(generated,skip_special_tokens=True)
  case=dict(name=name,input_ids=ids[0].tolist(),generated_ids=generated,text=text,eos=generated[-1] in eos,seconds=time.monotonic()-started)
  if name!='chinese':case['answer_correct']=text.strip()=='4'
  result['cases'].append(case);(a.output/'result.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n');print('INT4_CASE',json.dumps(case,ensure_ascii=False),flush=True)
 result['completed']=True;result['arithmetic_cases_pass']=all(c.get('answer_correct',True) for c in result['cases']);(a.output/'result.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
 print('QWEN35_INT4_REFERENCE_COMPLETE',result['arithmetic_cases_pass'],flush=True)
 if not result['arithmetic_cases_pass']:raise RuntimeError('INT4 qualification failed')
if __name__=='__main__':main()
