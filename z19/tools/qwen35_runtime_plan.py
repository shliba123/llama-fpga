#!/usr/bin/env python3
"""Build checked24-layer original-FP32 runtime addresses for the new pair ABI.

Not a platform load command. Two logical banks map to separate2GiB strides in
PS high DDR; platform HP/HPC routing and control integration remain separate.
"""
import argparse,json,math,struct
from pathlib import Path
from qwen35_state_layout import state_layout
from qwen35_weights import digest
from qwen35_compact_int4 import ABI as COMPACT_ABI, DTYPE as COMPACT_DTYPE, row_bytes


def build_plan(manifest, tokens=1024):
 compact=manifest['abi']==COMPACT_ABI
 int4=compact or manifest['abi']=='qwen35_w4a16_dualrow_v1'
 if compact and (tokens!=16384 or manifest.get('groups_per_packet')!=4 or manifest.get('header_bytes')!=16):raise ValueError('Unsupported compact weight format or context')
 if manifest['abi'] not in ('qwen35_exact_fp32_reference_v2','qwen35_w4a16_dualrow_v1',COMPACT_ABI) or manifest['alignment']!=256:raise ValueError('Unsupported aligned weight ABI')
 pinned={'Qwen/Qwen3.5-0.8B':'2fc06364715b967f1860aea9cf38778875588b17'}
 if int4:
  pinned['RikiyaT/Qwen3.5-0.8B-weight-space-programming']='d1671a178705bcab7644806d23c535517f35723b'
 if manifest['model'] not in pinned or manifest['revision'] != pinned[manifest['model']]:raise ValueError('Unrecognized model revision')
 if tokens not in (1024,16384) or (tokens==16384 and not int4):raise ValueError('Unsupported image context or weight format')
 if len(manifest['cores']) != 2:raise ValueError('Two weight banks required')
 state=state_layout(tokens,'float32');banks=[];maps=[]
 for c,record in enumerate(manifest['cores']):
  assert record['core']==c
  weight_base=0x800000000+c*0x80000000
  state_base=weight_base+((record['bytes']+(1<<21)-1)//(1<<21))*(1<<21)
  span=0x20000000 if tokens==16384 else 0x80000000
  if state_base+state['cores'][c]['arena_bytes']>weight_base+span:raise ValueError('State exceeds FPGA address window')
  entries={};end=0
  for t in record['tensors']:
   assert t['offset']%256==0 and t['offset']>=end
   if t['dtype']=='float32':assert t['bytes']==math.prod(t['shape'])*4
   else:
    assert int4 and t['dtype']==(COMPACT_DTYPE if compact else 'int4_group128_block80_dualrow') and len(t['shape'])==2
    rows,cols=t['shape'];assert rows%2==0 and cols%128==0
    row=row_bytes(cols) if compact else (cols//128)*80
    stripe=((rows//2*row+255)//256)*256
    assert t['stripe_bytes']==stripe and t['bytes']==2*stripe
   end=t['offset']+t['bytes'];assert end<=record['bytes']
   entries[t['name']]=dict(t,address=weight_base+t['offset'])
  maps.append(entries);banks.append(dict(core=c,weight_base=weight_base,weight_bytes=record['bytes'],state_base=state_base,state_bytes=state['cores'][c]['arena_bytes'],weight_file=record.get('file'),weight_sha256=record.get('sha256')))
 def tensor(c,name,shape):
  t=maps[c][name]
  if t['shape']!=shape:raise ValueError(f'Shape mismatch:{name}')
  return t
 layers=[]
 for layer in range(24):
  full=layer%4==3;stem=f'layers.{layer}.';cores=[]
  for c in range(2):
   if full:
    names=['self_attn.q_proj.weight','self_attn.gate_proj.weight','self_attn.k_proj.weight','self_attn.v_proj.weight','self_attn.o_proj.weight'];shapes=[[1024,1024],[1024,1024],[256,1024],[256,1024],[1024,1024]]
    params=[(4,'self_attn.q_norm.weight',[256]),(5,'self_attn.k_norm.weight',[256])]
   else:
    names=['linear_attn.in_proj_qkv.weight','linear_attn.in_proj_z.weight','linear_attn.in_proj_a.weight','linear_attn.in_proj_b.weight','linear_attn.out_proj.weight'];shapes=[[3072,1024],[1024,1024],[8,1024],[8,1024],[1024,1024]]
    params=[(7,'linear_attn.conv1d.weight',[3072,4]),(4,'linear_attn.norm.weight',[128]),(5,'linear_attn.dt_bias',[8]),(6,'linear_attn.negative_exp_A',[8])]
   addresses=[tensor(c,stem+n,s)['address'] for n,s in zip(names,shapes)]
   regions=state['cores'][c]['layers'][layer]['regions'];state_addresses=[banks[c]['state_base']+r['offset'] for r in regions]
   if full:
    assert state_addresses[1]-state_addresses[0]>=state['reserved_cache_tokens']*1024
   else:
    assert state_addresses[0]%65536==0 and abs(state_addresses[1]-state_addresses[0])>=0x80000
   addresses+=state_addresses
   addresses += [tensor(c,stem+'mlp.'+n+'.weight',shape)['address'] for n,shape in [('gate_proj',[1792,1024]),('up_proj',[1792,1024]),('down_proj',[1024,1792])]]
   assert all(x%256==0 and x<(1<<40) for x in addresses)
   cores.append(dict(core=c,bases=addresses,parameters=[dict(kind=kind,words=math.prod(shape),address=tensor(c,stem+name,shape)['address'],name=stem+name) for kind,name,shape in params]))
  layers.append(dict(layer=layer,full_attention=full,input_norm=tensor(0,stem+'input_layernorm.weight',[1024])['address'],post_norm=tensor(0,stem+'post_attention_layernorm.weight',[1024])['address'],cores=cores,rotary_runtime_parameter_kinds=[6,7] if full else []))
 abi='qwen35_decoder_pair_int4_runtime_v1' if int4 else 'qwen35_decoder_pair_runtime_v1'
 identity=0x51333502 if int4 else 0x51333501
 if tokens==16384:
  abi='qwen35_native_int4_16k_v1'
  identity=0x51333563
 if compact:
  abi='qwen35_native_int4_pack4_16k_v1'
  identity=0x51333566
 return dict(abi=abi,image_identity=identity,hardware_validated=False,platform_loadable=False,max_tokens=tokens,model=manifest['model'],revision=manifest['revision'],state_abi=state['abi_version'],banks=banks,embedding_bases=[tensor(c,'embed_tokens.weight',[124160,1024])['address'] for c in range(2)],final_norm=tensor(0,'norm.weight',[1024])['address'],vocabulary_shard_rows=124160,base_slot_order=['projection0','projection1','projection2','projection3','attention_out','state0','state1','mlp_gate','mlp_up','mlp_down'],layers=layers)


def write_binary(plan,path):
 with path.open('xb') as f:
  magic={'qwen35_decoder_pair_runtime_v1':0x35350402,'qwen35_decoder_pair_int4_runtime_v1':0x35350403,'qwen35_native_int4_16k_v1':0x35350404,'qwen35_native_int4_pack4_16k_v1':0x35350405}[plan['abi']]
  f.write(struct.pack('<III',magic,plan['max_tokens'],24))
  for b in plan['banks']:f.write(struct.pack('<QQQQ',b['weight_base'],b['weight_bytes'],b['state_base'],b['state_bytes']))
  f.write(struct.pack('<QQQ',*plan['embedding_bases'],plan['final_norm']))
  for layer in plan['layers']:
   f.write(struct.pack('<IQQ',int(layer['full_attention']),layer['input_norm'],layer['post_norm']))
   for slot in range(10):f.write(struct.pack('<QQ',*[c['bases'][slot] for c in layer['cores']]))
   for core in layer['cores']:
    f.write(struct.pack('<I',len(core['parameters'])))
    for p in core['parameters']:f.write(struct.pack('<IIQ',p['kind'],p['words'],p['address']))


def main():
 p=argparse.ArgumentParser();p.add_argument('--weights',type=Path,required=True);p.add_argument('--output',type=Path,required=True);p.add_argument('--context',type=int,choices=(1024,16384),default=1024);a=p.parse_args()
 if a.output.exists():raise ValueError('Preserve prior plan')
 manifest=json.loads((a.weights/'manifest.json').read_text())
 for bank in manifest['cores']:
  path=a.weights/bank['file']
  if path.stat().st_size!=bank['bytes'] or digest(path)!=bank['sha256']:raise ValueError('Weight file integrity failure')
 plan=build_plan(manifest,a.context);a.output.mkdir(parents=True);(a.output/'plan.json').write_text(json.dumps(plan,indent=2)+'\n');write_binary(plan,a.output/'plan.bin')
 print('QWEN35_RUNTIME_PLAN_PASS layers=24 banks=2 state_abi='+str(plan['state_abi']),flush=True)
if __name__=='__main__':main()
