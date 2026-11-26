#!/usr/bin/env python3
"""Qualify original Qwen3.5 signed group128 W4 with optional block A16."""
import argparse,json,time
from pathlib import Path
import torch
from transformers import AutoTokenizer,Qwen3_5ForConditionalGeneration
from qwen35_reference import sha256
from qwen35_int4 import quantize_weight,dequantize_weight,activation_reference,unpack_nibbles

def main():
 p=argparse.ArgumentParser();p.add_argument('--snapshot',type=Path,required=True);p.add_argument('--output',type=Path,required=True);p.add_argument('--quantized',type=Path);p.add_argument('--activation16',action='store_true');p.add_argument('--weight-group',type=int,choices=[32,64,128],default=128);p.add_argument('--max-new-tokens',type=int,default=32);a=p.parse_args()
 if a.output.exists():raise ValueError('Preserve previous results')
 pin=json.loads((a.snapshot/'model_files.json').read_text())
 assert pin['model']=='Qwen/Qwen3.5-0.8B' and pin['revision']=='2fc06364715b967f1860aea9cf38778875588b17'
 for n,m in pin['files'].items():assert sha256(a.snapshot/'model'/n)==m['sha256'],n
 torch.set_num_threads(8)
 model=Qwen3_5ForConditionalGeneration.from_pretrained(a.snapshot/'model',local_files_only=True,dtype=torch.float32,attn_implementation='eager').eval()
 tk=AutoTokenizer.from_pretrained(a.snapshot/'model',local_files_only=True)
 result=dict(model=pin['model'],revision=pin['revision'],weight_quantization=f'signed4_group{a.weight_group}_symmetric_RNE',activation_quantization='block_signed16_power2_RNE' if a.activation16 else 'FP32',hardware_validated=False,completed=False,matrices=[],cases=[])
 a.output.mkdir(parents=True)
 quantized={}
 if a.quantized:
  manifest=json.loads((a.quantized/'manifest.json').read_text());assert manifest['completed'] and manifest['revision']==pin['revision']
  quantized={m['name']:m for m in manifest['matrices']}
  result['weight_quantization']=manifest['algorithm'];result['quantized_manifest_sha256']=sha256(a.quantized/'manifest.json')
 with torch.no_grad():
  for name,w in model.named_parameters():
   if w.ndim!=2 or not ('language_model' in name or name=='lm_head.weight'):continue
   if a.quantized:
    meta=quantized[name];path=a.quantized/meta['file'];assert sha256(path)==meta['sha256'];data=torch.load(path,weights_only=True,map_location='cpu');assert data['shape']==list(w.shape)
    q=unpack_nibbles(data['packed']).reshape(w.shape[0],-1,data['group']);scale=data['scale']
   else:q,scale=quantize_weight(w,a.weight_group)
   reconstructed=dequantize_weight(q,scale)
   diff=(reconstructed-w).double();rel=float(torch.linalg.vector_norm(diff)/torch.linalg.vector_norm(w.double()))
   result['matrices'].append(dict(name=name,shape=list(w.shape),relative_l2=rel,nonzero_scale_min=float(scale[scale>0].min()) if (scale>0).any() else 0))
   w.copy_(reconstructed);del q,scale,reconstructed,diff
   print('INT4_WEIGHT',name,rel,flush=True)
 hooks=[]
 if a.activation16:
  for name,module in model.named_modules():
   if isinstance(module,torch.nn.Linear) and ('language_model' in name or name=='lm_head'):
    def pre(m,args):return (activation_reference(args[0]),*args[1:])
    hooks.append(module.register_forward_pre_hook(pre))
 prompts=[('arithmetic','What is 2 + 2? Answer with only the number.'),('blue8',' '.join(['blue']*8)+'\nWhat is 2 + 2? Answer with only the number.'),('blue32',' '.join(['blue']*32)+'\nWhat is 2 + 2? Answer with only the number.'),('chinese','请用中文简短介绍你自己。')]
 eos=model.generation_config.eos_token_id;eos=set(eos if isinstance(eos,list) else [eos])
 for name,prompt in prompts:
  ids=tk.apply_chat_template([dict(role='user',content=prompt)],enable_thinking=False,add_generation_prompt=True,return_tensors='pt')
  if not isinstance(ids,torch.Tensor):ids=ids['input_ids']
  feed=ids;cache=None;generated=[];started=time.monotonic()
  with torch.inference_mode():
   for _ in range(a.max_new_tokens):
    out=model(input_ids=feed,past_key_values=cache,use_cache=True,logits_to_keep=1);cache=out.past_key_values
    logits=out.logits[0,-1];assert torch.isfinite(logits).all();token=int(logits.argmax());generated.append(token)
    if token in eos:break
    feed=torch.tensor([[token]])
  text=tk.decode(generated,skip_special_tokens=True)
  case=dict(name=name,input_ids=ids[0].tolist(),generated_ids=generated,text=text,eos=generated[-1] in eos,seconds=time.monotonic()-started)
  if name!='chinese':case['answer_correct']=text.strip()=='4'
  result['cases'].append(case);(a.output/'result.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n');print('INT4_CASE',json.dumps(case,ensure_ascii=False),flush=True)
 result['completed']=True;result['arithmetic_cases_pass']=all(c.get('answer_correct',True) for c in result['cases']);(a.output/'result.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
 print('QWEN35_INT4_REFERENCE_COMPLETE',result['arithmetic_cases_pass'],flush=True)
 if not result['arithmetic_cases_pass']:raise RuntimeError('INT4 qualification failed')
if __name__=='__main__':main()
