#!/usr/bin/env python3
"""Exact FP32 reference weight ABI for the two-core Qwen3.5-0.8B port.

This is NOT the existing INT4 GEMV wire format. Dense matrices are row-major;
column-sharded output/down projections produce partial sums that must be added.
"""
import argparse
import hashlib
import json
from pathlib import Path


def split_layer(weights, kind, core):
    import torch
    if core not in (0, 1):
        raise ValueError('core must be 0 or 1')
    if kind not in ('linear_attention', 'full_attention'):
        raise ValueError('unknown layer kind')
    w = {k: v.float() for k, v in weights.items()}
    result = {name: 1 + w[name] for name in ('input_layernorm.weight', 'post_attention_layernorm.weight')}
    for name in ('gate_proj', 'up_proj'):
        result[f'mlp.{name}.weight'] = w[f'mlp.{name}.weight'][core*1792:(core+1)*1792]
    result['mlp.down_proj.weight'] = w['mlp.down_proj.weight'][:, core*1792:(core+1)*1792]
    if kind == 'linear_attention':
        p = 'linear_attn.'
        result[p+'in_proj_qkv.weight'] = w[p+'in_proj_qkv.weight'].reshape(3,16,128,1024)[:,core*8:(core+1)*8].reshape(3072,1024)
        result[p+'conv1d.weight'] = w[p+'conv1d.weight'].reshape(3,16,128,4)[:,core*8:(core+1)*8].reshape(3072,4)
        for name in ('in_proj_a.weight','in_proj_b.weight','dt_bias','A_log'):
            result[p+name] = w[p+name][core*8:(core+1)*8]
        result[p+'negative_exp_A'] = -torch.exp(result.pop(p+'A_log'))
        result[p+'in_proj_z.weight'] = w[p+'in_proj_z.weight'][core*1024:(core+1)*1024]
        result[p+'out_proj.weight'] = w[p+'out_proj.weight'][:,core*1024:(core+1)*1024]
        result[p+'norm.weight'] = w[p+'norm.weight']  # gated RMS uses raw gamma
    else:
        p = 'self_attn.'
        q, gate = w[p+'q_proj.weight'].reshape(8,512,1024)[core*4:(core+1)*4].chunk(2,dim=1)
        result[p+'q_proj.weight'] = q.reshape(1024,1024)
        result[p+'gate_proj.weight'] = gate.reshape(1024,1024)
        for name in ('k_proj','v_proj'):
            result[p+name+'.weight'] = w[p+name+'.weight'][core*256:(core+1)*256]
        for name in ('q_norm','k_norm'):
            result[p+name+'.weight'] = 1+w[p+name+'.weight']
        result[p+'o_proj.weight'] = w[p+'o_proj.weight'][:,core*1024:(core+1)*1024]
    return {k: v.contiguous() for k,v in result.items()}


def digest(path):
    h=hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda:f.read(8<<20),b''):h.update(block)
    return h.hexdigest()


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--snapshot',type=Path,required=True)
    p.add_argument('--output',type=Path,required=True)
    p.add_argument('--write-fp32',action='store_true')
    a=p.parse_args()
    import torch
    from safetensors import safe_open
    torch.set_num_threads(4)
    if a.output.exists():raise ValueError('Preserve prior export; choose a new output')
    pin=json.loads((a.snapshot/'model_files.json').read_text())
    if pin['model']!='Qwen/Qwen3.5-0.8B' or pin['revision']!='2fc06364715b967f1860aea9cf38778875588b17':raise ValueError('Original pinned model required')
    for name,meta in pin['files'].items():
        path=a.snapshot/'model'/name
        if path.stat().st_size!=meta['bytes'] or digest(path)!=meta['sha256']:raise ValueError(f'Snapshot mismatch: {name}')
    config=json.loads((a.snapshot/'model/config.json').read_text())['text_config']
    required={'hidden_size':1024,'intermediate_size':3584,'num_hidden_layers':24,'num_attention_heads':8,'num_key_value_heads':2,'head_dim':256,'vocab_size':248320,'linear_num_key_heads':16,'linear_num_value_heads':16,'linear_key_head_dim':128,'linear_value_head_dim':128,'linear_conv_kernel_dim':4}
    if any(config.get(k)!=v for k,v in required.items()):raise ValueError('Unsupported geometry')
    kinds=(['linear_attention']*3+['full_attention'])*6
    if config['layer_types']!=kinds:raise ValueError('Unsupported schedule')
    # Tied output embedding must be explicit; no silently missing lm_head.
    root=json.loads((a.snapshot/'model/config.json').read_text())
    if not root.get('tie_word_embeddings',config.get('tie_word_embeddings',False)):raise ValueError('Expected tied embedding')
    index=json.loads((a.snapshot/'model/model.safetensors.index.json').read_text())['weight_map']
    handles={name:safe_open(a.snapshot/'model'/name,framework='pt',device='cpu') for name in set(index.values())}
    def tensor(name):return handles[index[name]].get_tensor(name)
    prefix='model.language_model.'
    a.output.mkdir(parents=True)
    manifest={'model':pin['model'],'revision':pin['revision'],'abi':'qwen35_exact_fp32_reference_v2','board_loadable':False,'dense_format':'row_major_fp32_le_not_INT4_transport','alignment':256,'projection_reduction':'sum both cores out_proj/o_proj and down_proj partial results before residual','norm_gamma':'ordinary norms precompute 1+weight; linear gated norm raw weight','embedding':'vocabulary rows split in halves; fetch row from owning core and broadcast; tied lm_head reuses same tensor','source_manifest_sha256':digest(a.snapshot/'model_files.json'),'cores':[]}
    for core in range(2):
        entries=[];offset=0
        stream=(a.output/f'core{core}.fp32.bin').open('xb') if a.write_fp32 else None
        def append(name,t):
            nonlocal offset
            t=t.float().contiguous();size=t.numel()*4;aligned=(offset+255)//256*256
            if stream:stream.write(bytes(aligned-offset));stream.write(t.numpy().astype('<f4',copy=False).tobytes())
            entries.append({'name':name,'offset':aligned,'bytes':size,'shape':list(t.shape),'dtype':'float32'});offset=aligned+size
        try:
            append('embed_tokens.weight',tensor(prefix+'embed_tokens.weight')[core*124160:(core+1)*124160])
            append('norm.weight',1+tensor(prefix+'norm.weight').float())
            for layer,kind in enumerate(kinds):
                stem=f'{prefix}layers.{layer}.'
                w={k[len(stem):]:tensor(k) for k in index if k.startswith(stem)}
                for name,t in split_layer(w,kind,core).items():append(f'layers.{layer}.{name}',t)
        finally:
            if stream:stream.close()
        entry={'core':core,'bytes':offset,'tensors':entries}
        if a.write_fp32:entry.update(file=f'core{core}.fp32.bin',sha256=digest(a.output/f'core{core}.fp32.bin'))
        manifest['cores'].append(entry)
    (a.output/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    print('QWEN35_EXACT_WEIGHT_EXPORT_COMPLETE', [c['bytes'] for c in manifest['cores']],flush=True)

if __name__=='__main__':main()
