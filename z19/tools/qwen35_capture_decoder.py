#!/usr/bin/env python3
"""Original FP32 decoder layer boundaries for two-core RTL integration tests."""
import argparse,json
from pathlib import Path
import torch
from transformers import AutoTokenizer,Qwen3_5ForConditionalGeneration
from qwen35_reference import sha256

def main():
 p=argparse.ArgumentParser();p.add_argument('--snapshot',type=Path,required=True);p.add_argument('--output',type=Path,required=True);p.add_argument('--prefix-tokens',type=int);p.add_argument('--quantized',type=Path);p.add_argument('--activation16',action='store_true');p.add_argument('--rtl-dense',action='store_true');p.add_argument('--append-reference',type=Path);p.add_argument('--append-count',type=int,default=0);a=p.parse_args()
 if a.output.exists():raise ValueError('Preserve prior capture')
 torch.set_num_threads(8)
 pin=json.loads((a.snapshot/'model_files.json').read_text())
 assert pin['model']=='Qwen/Qwen3.5-0.8B' and pin['revision']=='2fc06364715b967f1860aea9cf38778875588b17'
 for name,meta in pin['files'].items():assert sha256(a.snapshot/'model'/name)==meta['sha256'],name
 model=Qwen3_5ForConditionalGeneration.from_pretrained(a.snapshot/'model',local_files_only=True,dtype=torch.float32,attn_implementation='eager').eval()
 if a.quantized:
  from qwen35_int4 import unpack_nibbles,dequantize_weight,activation_reference
  manifest=json.loads((a.quantized/'manifest.json').read_text())
  assert manifest['completed'] and manifest['revision']==pin['revision'] and manifest['group']==128
  matrices={m['name']:m for m in manifest['matrices']}
  with torch.no_grad():
   for name,w in model.named_parameters():
    if w.ndim!=2 or not ('language_model' in name or name=='lm_head.weight'):continue
    meta=matrices[name];path=a.quantized/meta['file'];assert sha256(path)==meta['sha256']
    d=torch.load(path,weights_only=True,map_location='cpu');assert d['shape']==list(w.shape)
    w.copy_(dequantize_weight(unpack_nibbles(d['packed']).reshape(w.shape[0],-1,128),d['scale']))
  if a.rtl_dense:
   if not a.activation16:raise ValueError('RTL dense requires A16')
   from qwen35_int4_dense_reference import dense_reference
   for name,module in model.named_modules():
    if not isinstance(module,torch.nn.Linear) or not ('language_model' in name or name=='lm_head'):continue
    key=name+'.weight' if name!='lm_head' else 'model.language_model.embed_tokens.weight'
    meta=matrices[key];d=torch.load(a.quantized/meta['file'],weights_only=True,map_location='cpu')
    codes=unpack_nibbles(d['packed']).reshape(d['shape']);scales=d['scale']
    shards=2 if name.endswith(('.down_proj','.out_proj','.o_proj')) else 1
    def forward(x,codes=codes,scales=scales,shards=shards):return dense_reference(x,codes,scales,shards)
    module.forward=forward
  elif a.activation16:
   for name,module in model.named_modules():
    if isinstance(module,torch.nn.Linear) and ('language_model' in name or name=='lm_head'):
     module.register_forward_pre_hook(lambda m,args:(activation_reference(args[0]),*args[1:]))
 elif a.activation16:raise ValueError('A16 capture requires explicit quantized weights')
 tk=AutoTokenizer.from_pretrained(a.snapshot/'model',local_files_only=True)
 ids=tk.apply_chat_template([dict(role='user',content=' '.join(['blue']*32)+'\nWhat is 2 + 2? Answer with only the number.')],enable_thinking=False,add_generation_prompt=True,return_tensors='pt')
 if not isinstance(ids,torch.Tensor):ids=ids['input_ids']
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
