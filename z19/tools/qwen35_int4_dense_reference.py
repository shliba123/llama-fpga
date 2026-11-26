"""Independent integer-group dense arithmetic oracle for the W4A16 RTL contract."""
import torch
from qwen35_int4 import quantize_activation

def dense_reference(x,codes,scales,column_shards=1):
    rows,cols=codes.shape
    shape=x.shape[:-1];qa,sa=quantize_activation(x)
    qa=qa.reshape(-1,cols//128,128);sa=sa.reshape(-1,cols//128)
    groups=cols//128
    assert groups%column_shards==0
    partial=[]
    for shard in range(column_shards):
        acc=torch.zeros((qa.shape[0],rows),dtype=torch.float64,device=x.device)
        for group in range(shard*groups//column_shards,(shard+1)*groups//column_shards):
            # FP64 exactly represents these integer dot products (bound <2**29).
            dot=qa[:,group].double()@codes[:,group*128:(group+1)*128].double().T
            scaled=(dot.float()*sa[:,group,None])*scales[None,:,group]
            acc+=scaled.double()
        partial.append(acc.float())
    result=partial[0]
    for p in partial[1:]:result=result+p
    return result.reshape(*shape,rows)
