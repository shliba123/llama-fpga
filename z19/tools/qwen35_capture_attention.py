#!/usr/bin/env python3
"""Capture/verify all six trained full-attention layers, without FPGA access."""
import argparse,json
from pathlib import Path
import torch
from transformers import AutoTokenizer,Qwen3_5ForConditionalGeneration
from qwen35_reference import sha256
from qwen35_attention_reference import full_attention

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--snapshot',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
 if a.output.exists():raise ValueError('Preserve prior results')
 torch.set_num_threads(8)
 pin=json.loads((a.snapshot/'model_files.json').read_text());assert pin['model']=='Qwen/Qwen3.5-0.8B'
 for name,meta in pin['files'].items():assert sha256(a.snapshot/'model'/name)==meta['sha256'],name
 model=Qwen3_5ForConditionalGeneration.from_pretrained(a.snapshot/'model',local_files_only=True,dtype=torch.float32,attn_implementation='eager').eval()
 tk=AutoTokenizer.from_pretrained(a.snapshot/'model',local_files_only=True)
 ids=tk.apply_chat_template([dict(role='user',content=' '.join(['blue']*32)+'\nWhat is 2 + 2? Answer with only the number.')],enable_thinking=False,add_generation_prompt=True,return_tensors='pt')
 if not isinstance(ids,torch.Tensor):ids=ids['input_ids']
 a.output.mkdir(parents=True)
 result=dict(model=pin['model'],revision=pin['revision'],input_ids=ids[0].tolist(),layers=[],completed=False,hardware_validated=False)
 def make_hook(name):
  def hook(module,inputs,kwargs,output):
   x=kwargs.get('hidden_states',inputs[0] if inputs else None)
   cos,sin=kwargs['position_embeddings'];mask=kwargs['attention_mask'];weights=module.state_dict()
   actual,k,v=full_attention(x,weights,cos,sin,mask)
   reference=output[0]
   error=((actual-reference).norm()/reference.norm().clamp_min(1e-12)).item()
   assert torch.isfinite(actual).all() and error<1e-5,(name,error)
   reduced,_,_=full_attention(x,weights,cos,sin,mask,kv_fp16=True)
   kv_error=((reduced-reference).norm()/reference.norm().clamp_min(1e-12)).item()
   result['layers'].append(dict(name=name,relative_l2=error,fp16_kv_relative_l2=kv_error,rotary_dim=cos.shape[-1]))
   if len(result['layers'])==1:
    torch.save(dict(weights=weights,input=x,cos=cos,sin=sin,mask=mask,output=reference,key=k,value=v),a.output/'first_full_attention.pt')
    result['fixture_sha256']=sha256(a.output/'first_full_attention.pt')
   print(name,'relative_l2',error,'fp16_kv_relative_l2',kv_error,flush=True)
  return hook
 handles=[m.register_forward_hook(make_hook(n),with_kwargs=True) for n,m in model.named_modules() if m.__class__.__name__=='Qwen3_5Attention']
 assert len(handles)==6
 with torch.inference_mode():model(input_ids=ids,use_cache=False,logits_to_keep=1)
 for handle in handles:handle.remove()
 assert len(result['layers'])==6
 result['completed']=True;(a.output/'capture.json').write_text(json.dumps(result,indent=2)+'\n')
 print('QWEN35_FULL_ATTENTION_CAPTURE_PASS',flush=True)
if __name__=='__main__':main()
