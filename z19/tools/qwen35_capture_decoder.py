#!/usr/bin/env python3
"""Original FP32 decoder layer boundaries for two-core RTL integration tests."""
import argparse,json
from pathlib import Path
import torch
from qwen35_reference import REVISION, blue_prompt, load_text_model, prompt_ids, sha256, verify_snapshot

def main():
 p=argparse.ArgumentParser();p.add_argument('--snapshot',type=Path,required=True);p.add_argument('--output',type=Path,required=True);p.add_argument('--prefix-tokens',type=int);p.add_argument('--quantized',type=Path);p.add_argument('--activation16',action='store_true');p.add_argument('--rtl-dense',action='store_true');p.add_argument('--append-reference',type=Path);p.add_argument('--append-count',type=int,default=0);a=p.parse_args()
 if a.output.exists():raise ValueError('Preserve prior capture')
 torch.set_num_threads(8)
 pin = verify_snapshot(a.snapshot, revision=REVISION)
 model, tk = load_text_model(a.snapshot/'model', torch.float32)
 if a.quantized:
  from qwen35_int4 import (dequantize_weight, read_matrix, register_activation16,
                           text_linears, text_matrices, unpack_nibbles)
  manifest=json.loads((a.quantized/'manifest.json').read_text())
  assert manifest['completed'] and manifest['revision']==pin['revision'] and manifest['group']==128
  matrices={m['name']:m for m in manifest['matrices']}
  with torch.no_grad():
   for name, w in text_matrices(model):
    d = read_matrix(a.quantized, matrices[name], w.shape)
    w.copy_(dequantize_weight(unpack_nibbles(d['packed']).reshape(w.shape[0],-1,128),d['scale']))
  if a.rtl_dense:
   if not a.activation16:raise ValueError('RTL dense requires A16')
   from qwen35_int4_dense_reference import dense_reference
   for name, module in text_linears(model):
    key=name+'.weight' if name!='lm_head' else 'model.language_model.embed_tokens.weight'
    meta=matrices[key];d=torch.load(a.quantized/meta['file'],weights_only=True,map_location='cpu')
    codes=unpack_nibbles(d['packed']).reshape(d['shape']);scales=d['scale']
    shards=2 if name.endswith(('.down_proj','.out_proj','.o_proj')) else 1
    def forward(x,codes=codes,scales=scales,shards=shards):return dense_reference(x,codes,scales,shards)
    module.forward=forward
  elif a.activation16:
   register_activation16(model)
 elif a.activation16:raise ValueError('A16 capture requires explicit quantized weights')
 ids = prompt_ids(tk, blue_prompt(32))
 if a.prefix_tokens is not None:
  if not 1<=a.prefix_tokens<=ids.shape[1]:raise ValueError('Invalid prefix length')
  ids=ids[:,:a.prefix_tokens]
 if a.append_count:
  if a.prefix_tokens is not None or not a.append_reference:raise ValueError('Continuation requires complete prompt and reference')
  ref=json.loads(a.append_reference.read_text())
  assert ref['model']==pin['model'] and ref['revision']==pin['revision'] and ref['completed']
  if a.quantized:assert ref['quantized_manifest_sha256']==sha256(a.quantized/'manifest.json')
  else:assert ref['dtype']=='float32'
  case=next(c for c in ref['cases'] if c['name']=='blue32')
  assert ids[0].tolist()==case['input_ids'] and 0<a.append_count<len(case['generated_ids'])
  ids=torch.cat((ids,torch.tensor([case['generated_ids'][:a.append_count]],dtype=ids.dtype)),dim=1)
 layers=[]
 def make_hook(name):
  def hook(module,inputs,kwargs,output):
   x=kwargs.get('hidden_states',inputs[0] if inputs else None);y=output[0] if isinstance(output,tuple) else output
   assert x.shape==y.shape and x.shape[-1]==1024 and torch.isfinite(y).all()
   layers.append(dict(name=name,input=x.detach().clone(),output=y.detach().clone()))
   print('DECODER_CAPTURE',name,tuple(x.shape),flush=True)
  return hook
 handles=[m.register_forward_hook(make_hook(n),with_kwargs=True) for n,m in model.named_modules() if m.__class__.__name__=='Qwen3_5DecoderLayer']
 assert len(handles)==24,len(handles)
 with torch.inference_mode():output=model(input_ids=ids,use_cache=False,logits_to_keep=0 if a.append_count else 1)
 for h in handles:h.remove()
 assert len(layers)==24
 a.output.mkdir(parents=True);torch.save(dict(input_ids=ids,layers=layers,logits=output.logits.detach()),a.output/'decoder_layers.pt')
 (a.output/'capture.json').write_text(json.dumps(dict(model=pin['model'],revision=pin['revision'],dtype='float32',quantized_manifest_sha256=sha256(a.quantized/'manifest.json') if a.quantized else None,activation16=a.activation16,rtl_dense=a.rtl_dense,layers=24,tokens=ids.shape[1],next_token=int(output.logits[0,-1].argmax()),fixture_sha256=sha256(a.output/'decoder_layers.pt'),hardware_validated=False),indent=2)+'\n')
 print('QWEN35_DECODER_CAPTURE_PASS',flush=True)
if __name__=='__main__':main()
