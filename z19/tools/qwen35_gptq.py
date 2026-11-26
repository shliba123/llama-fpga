#!/usr/bin/env python3
"""CPU calibration and signed W4 error-feedback quantization for this port.

Algorithm reference: Frantar et al., GPTQ (ICLR 2023), Algorithm 1;
https://github.com/IST-DASLab/gptq . No activation ordering: contiguous hardware
column groups are preserved. Calibration prompts exclude the held-out blue tests.
"""
import argparse,json,time
from pathlib import Path
import torch
from transformers import AutoTokenizer,Qwen3_5ForConditionalGeneration
from qwen35_reference import sha256
from qwen35_int4 import quantize_weight,pack_nibbles

CALIBRATION=[
 ('Calculate 7 + 5 and explain briefly.','7 + 5 = 12. Adding five to seven gives twelve.'),
 ('What is 9 times 6?','9 times 6 is 54.'),
 ('Explain how rain forms in simple words.','Water evaporates, cools into clouds, and falls as rain when droplets become heavy.'),
 ('Write Python code to sum a list.','def total(values):\n    return sum(values)'),
 ('Summarize why regular exercise helps.','Exercise strengthens muscles and supports cardiovascular health, sleep, and overall fitness.'),
 ('Name three fruits.','Apples, bananas, and oranges.'),
 ('Translate good morning into Chinese.','早上好。'),
 ('请解释什么是计算机内存。','计算机内存用于暂时存放正在运行的程序和数据。处理器通过读取内存执行计算，断电后普通内存中的内容通常不会保留。'),
 ('计算十三减去八。','十三减去八等于五。'),
 ('写一段介绍春天的文字。','春天到了，天气逐渐变暖，树木长出新叶，花朵开放。人们可以到户外散步，欣赏自然的变化。'),
 ('如何给列表中的数字排序？','在 Python 中，可以使用 sorted 函数生成排序后的新列表，也可以使用列表的 sort 方法原地排序。'),
 ('Explain the difference between a stack and a queue.','A stack removes the most recently added element first. A queue removes the earliest added element first.'),
 ('A train travels 60 kilometers each hour for three hours. How far does it go?','The distance is 60 multiplied by 3, which is 180 kilometers.'),
 ('List the months January through June.','January, February, March, April, May, June.'),
 ('red '*24+'\nName the repeated word.','The repeated word is red.'),
 ('绿色 '*24+'\n前面的重复词语是什么？','重复的词语是绿色。'),
 ('Describe a safe way to back up documents.','Keep a second copy on separate storage, and check that you can restore the files.'),
 ('What does a function return in programming?','A function returns a value to its caller. Some functions instead perform an action without returning useful data.'),
 ('计算十二乘以七。','十二乘以七等于八十四。'),
 ('Explain a fraction with an example.','A fraction represents part of a whole. One quarter means one of four equal parts.'),
 ('Write a polite email asking to change a meeting time.','Hello, could we move our meeting to tomorrow afternoon? Please let me know what time works for you. Thank you.'),
 ('请用两句话介绍图书馆。','图书馆收藏书籍和其他资料，供人们阅读和借阅。它也为学习和研究提供安静的空间。'),
 ('What is the capital of France?','The capital of France is Paris.'),
 ('Give an example of cause and effect.','If a plant receives no water for a long time, its leaves may wilt. Lack of water is the cause, and wilting is the effect.'),
]

def quantize_gptq(weight,hessian,group=128,damping=.01):
    rows,cols=weight.shape
    if cols%group:raise ValueError('Group shape')
    h=hessian.float().clone()
    dead=h.diagonal()==0
    h.diagonal()[dead]=1
    h.diagonal().add_(damping*h.diagonal().mean())
    upper=torch.linalg.cholesky(torch.cholesky_inverse(torch.linalg.cholesky(h)),upper=True)
    codes=torch.empty((rows,cols),dtype=torch.int8)
    scales=torch.empty((rows,cols//group),dtype=torch.float32)
    # Tile vocabulary rows to bound temporary working storage.
    for r0 in range(0,rows,4096):
        r1=min(rows,r0+4096);w=weight[r0:r1].float().clone();w[:,dead]=0
        for c0 in range(0,cols,group):
            c1=c0+group;block=w[:,c0:c1].clone()
            scale=(block.abs().amax(1)/7).clamp_min(2.0**-126)
            scales[r0:r1,c0//group]=scale
            residual=torch.empty_like(block)
            for j in range(group):
                col=c0+j
                q=torch.round(block[:,j]/scale).clamp(-7,7)
                codes[r0:r1,col]=q.to(torch.int8)
                error=(block[:,j]-q*scale)/upper[col,col]
                residual[:,j]=error
                block[:,j:].sub_(error[:,None]*upper[col,col:c1][None,:])
            if c1<cols:w[:,c1:].sub_(residual@upper[c0:c1,c1:])
    return codes.reshape(rows,-1,group),scales

def main():
 p=argparse.ArgumentParser();p.add_argument('--snapshot',type=Path,required=True);p.add_argument('--output',type=Path,required=True);p.add_argument('--group',type=int,choices=[32,64,128],default=128);a=p.parse_args()
 if a.output.exists():raise ValueError('Preserve prior quantization')
 torch.set_num_threads(8)
 pin=json.loads((a.snapshot/'model_files.json').read_text());assert pin['model']=='Qwen/Qwen3.5-0.8B' and pin['revision']=='2fc06364715b967f1860aea9cf38778875588b17'
 for n,m in pin['files'].items():assert sha256(a.snapshot/'model'/n)==m['sha256']
 a.output.mkdir(parents=True);(a.output/'calibration.json').write_text(json.dumps(CALIBRATION,ensure_ascii=False,indent=2)+'\n')
 model=Qwen3_5ForConditionalGeneration.from_pretrained(a.snapshot/'model',local_files_only=True,dtype=torch.float32,attn_implementation='eager').eval();tk=AutoTokenizer.from_pretrained(a.snapshot/'model',local_files_only=True)
 hs={};samples={};hooks=[]
 for name,m in model.named_modules():
  if not isinstance(m,torch.nn.Linear) or not ('language_model' in name or name=='lm_head'):continue
  hs[name]=torch.zeros((m.in_features,m.in_features));samples[name]=0
  def capture(module,args,name=name):
   x=args[0].detach().float().reshape(-1,args[0].shape[-1]);hs[name].addmm_(x.T,x);samples[name]+=len(x)
  hooks.append(m.register_forward_pre_hook(capture))
 with torch.inference_mode():
  for i,(user,assistant) in enumerate(CALIBRATION):
   ids=tk.apply_chat_template([dict(role='user',content=user),dict(role='assistant',content=assistant)],enable_thinking=False,add_generation_prompt=False,return_tensors='pt')
   if not isinstance(ids,torch.Tensor):ids=ids['input_ids']
   model(input_ids=ids,use_cache=False,logits_to_keep=0)
   print('GPTQ_CALIBRATION',i+1,len(CALIBRATION),ids.shape[1],flush=True)
 for h in hooks:h.remove()
 manifest=dict(model=pin['model'],revision=pin['revision'],algorithm='GPTQ contiguous symmetric signed4',group=a.group,completed=False,calibration_sha256=sha256(a.output/'calibration.json'),matrices=[])
 with torch.no_grad():
  for name,w in model.named_parameters():
   if w.ndim!=2 or not ('language_model' in name or name=='lm_head.weight'):continue
   key='lm_head' if name.endswith('embed_tokens.weight') else name.removesuffix('.weight')
   h=hs.pop(key)/samples[key];started=time.monotonic();q,scale=quantize_gptq(w,h,a.group)
   filename=f'matrix{len(manifest["matrices"]):03d}.pt'
   torch.save(dict(packed=pack_nibbles(q),scale=scale,shape=list(w.shape),group=a.group),a.output/filename)
   entry=dict(name=name,file=filename,shape=list(w.shape),sha256=sha256(a.output/filename),seconds=time.monotonic()-started,calibration_vectors=samples[key]);manifest['matrices'].append(entry)
   (a.output/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n');print('GPTQ_MATRIX',json.dumps(entry),flush=True)
   del h,q,scale
 manifest['completed']=True;(a.output/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n');print('QWEN35_GPTQ_EXPORT_COMPLETE',flush=True)
if __name__=='__main__':main()
