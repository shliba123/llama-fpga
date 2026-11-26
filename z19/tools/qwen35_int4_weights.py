#!/usr/bin/env python3
"""Export exact calibrated codes into dual-engine group128/block80 row stripes."""
import argparse,json,struct,math
from pathlib import Path
import torch
from safetensors import safe_open
from qwen35_weights import split_layer,digest
from qwen35_int4 import unpack_nibbles,pack_nibbles

def encode_matrix(q,scale):
 rows,cols=q.shape
 if rows%2 or cols%128 or scale.shape!=(rows,cols//128):raise ValueError('Dual W4 geometry')
 if (q < -7).any() or (q > 7).any() or not torch.isfinite(scale).all() or (scale<0).any():raise ValueError('Invalid code/scale')
 groups=cols//128;stripe_bytes=((rows//2*groups*80+255)//256)*256
 # Each80-byte group: float32 scale,12zero bytes,64packedweight bytes.
 raw=torch.zeros((rows,groups,80),dtype=torch.uint8)
 raw[:,:,:4]=scale.contiguous().view(torch.uint8).reshape(rows,groups,4)
 raw[:,:,16:]=pack_nibbles(q).reshape(rows,groups,64)
 payload=bytearray()
 for parity in [0,1]:
  part=raw[parity::2].contiguous().numpy().tobytes();payload.extend(part);payload.extend(bytes(stripe_bytes-len(part)))
 return bytes(payload),stripe_bytes

def main():
 p=argparse.ArgumentParser();p.add_argument('--snapshot',type=Path,required=True);p.add_argument('--quantized',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
 if a.output.exists():raise ValueError('Preserve existing export')
 torch.set_num_threads(4);pin=json.loads((a.snapshot/'model_files.json').read_text());qm=json.loads((a.quantized/'manifest.json').read_text())
 assert pin['model']=='Qwen/Qwen3.5-0.8B' and pin['revision']=='2fc06364715b967f1860aea9cf38778875588b17'
 assert qm['completed'] and qm['group']==128 and qm['model']==pin['model'] and qm['revision']==pin['revision']
 for n,m in pin['files'].items():assert digest(a.snapshot/'model'/n)==m['sha256']
 quant={m['name']:m for m in qm['matrices']}
 index=json.loads((a.snapshot/'model/model.safetensors.index.json').read_text())['weight_map'];handles={n:safe_open(a.snapshot/'model'/n,framework='pt',device='cpu') for n in set(index.values())}
 def tensor(n):return handles[index[n]].get_tensor(n)
 def coded(n):
  m=quant[n];p=a.quantized/m['file'];assert digest(p)==m['sha256'];d=torch.load(p,weights_only=True,map_location='cpu');assert d['group']==128 and d['shape']==m['shape']
  return unpack_nibbles(d['packed']).reshape(d['shape']),d['scale']
 a.output.mkdir(parents=True);prefix='model.language_model.'
 manifest=dict(model=pin['model'],revision=pin['revision'],abi='qwen35_w4a16_dualrow_v1',alignment=256,group=128,block_bytes=80,weight_bits=4,activation_bits=16,weight_zero_point=0,packed_order='low nibble first signed two complement',matrix_order='even rows then odd rows; each stripe padded256',source_quantized_manifest_sha256=digest(a.quantized/'manifest.json'),source_manifest_sha256=digest(a.snapshot/'model_files.json'),board_loadable=False,cores=[])
 streams=[(a.output/f'core{c}.int4.bin').open('xb') for c in range(2)];records=[dict(core=c,file=f'core{c}.int4.bin',bytes=0,tensors=[]) for c in range(2)]
 def append(c,name,t,scale=None):
  r=records[c];offset=(r['bytes']+255)//256*256;streams[c].write(bytes(offset-r['bytes']))
  if scale is None:
   raw=t.float().contiguous().numpy().astype('<f4',copy=False).tobytes();entry=dict(name=name,offset=offset,bytes=len(raw),shape=list(t.shape),dtype='float32')
  else:
   raw,stripe=encode_matrix(t.to(torch.int8),scale);entry=dict(name=name,offset=offset,bytes=len(raw),shape=list(t.shape),dtype='int4_group128_block80_dualrow',stripe_bytes=stripe)
  streams[c].write(raw);r['bytes']=offset+len(raw);r['tensors'].append(entry)
 try:
  q,scale=coded(prefix+'embed_tokens.weight')
  for c in range(2):append(c,'embed_tokens.weight',q[c*124160:(c+1)*124160],scale[c*124160:(c+1)*124160]);append(c,'norm.weight',1+tensor(prefix+'norm.weight').float())
  del q,scale
  for layer in range(24):
   stem=f'{prefix}layers.{layer}.';kind='full_attention' if layer%4==3 else 'linear_attention'
   original={n[len(stem):]:tensor(n) for n in index if n.startswith(stem)};code_weights=dict(original);scale_weights=dict(original)
   dense_names=set()
   for n in original:
    if stem+n in quant:
     q,scale=coded(stem+n);code_weights[n]=q.float();scale_weights[n]=scale.repeat_interleave(128,dim=1);dense_names.add(n)
   for c in range(2):
    values=split_layer(original,kind,c);codes=split_layer(code_weights,kind,c);scales=split_layer(scale_weights,kind,c)
    for n,t in values.items():
     # Full attention q_proj is split into Q and gate tensors by split_layer.
     is_dense=n in dense_names or (kind=='full_attention' and n=='self_attn.gate_proj.weight')
     if is_dense:append(c,f'layers.{layer}.{n}',codes[n],scales[n].reshape(t.shape[0],-1,128)[:,:,0].contiguous())
     else:append(c,f'layers.{layer}.{n}',t)
   print('INT4_SHARDED_LAYER',layer,flush=True)
 finally:
  for stream in streams:stream.close()
 for r in records:r['sha256']=digest(a.output/r['file'])
 manifest['cores']=records;(a.output/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n');print('QWEN35_INT4_DUALROW_EXPORT_PASS',[r['bytes'] for r in records],flush=True)
if __name__=='__main__':main()
