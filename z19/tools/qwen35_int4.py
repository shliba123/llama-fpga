"""INT4 numerical contract shared by exporter and software qualification."""
import torch

GROUP = 128


def text_matrices(model):
    for name, weight in model.named_parameters():
        if weight.ndim == 2 and ('language_model' in name or name == 'lm_head.weight'):
            yield name, weight


def text_linears(model):
    for name, module in model.named_modules():
        if isinstance(module, torch.nn.Linear) and ('language_model' in name or name == 'lm_head'):
            yield name, module


def read_matrix(directory, entry, shape):
    from qwen35_reference import sha256
    path = directory / entry['file']
    if sha256(path) != entry['sha256']:
        raise ValueError(f'Quantized weight digest mismatch: {path}')
    data = torch.load(path, weights_only=True, map_location='cpu')
    if data['shape'] != list(shape):
        raise ValueError(f'Quantized weight shape mismatch: {path}')
    return data


def register_activation16(model):
    def quantized_input(module, args):
        return (activation_reference(args[0]), *args[1:])
    for _, module in text_linears(model):
        module.register_forward_pre_hook(quantized_input)


def quantize_weight(weight, group=GROUP):
    if weight.ndim != 2 or weight.shape[1] % group:
        raise ValueError('Dense matrix columns must be group aligned')
    w=weight.float().reshape(weight.shape[0],-1,group)
    if not torch.isfinite(w).all():raise ValueError('Nonfinite weight')
    maximum=w.abs().amax(-1)
    scale=torch.where(maximum==0,maximum,(maximum/7).clamp_min(2.0**-149))
    safe=torch.where(maximum==0,torch.ones_like(scale),scale)
    q=torch.round(w/safe.unsqueeze(-1)).clamp(-7,7).to(torch.int8)
    return q,scale

def dequantize_weight(q,scale):
    return (q.float()*scale.unsqueeze(-1)).flatten(-2)

def quantize_activation(x, group=GROUP):
    if x.shape[-1]%group:raise ValueError('Activation shape')
    blocks=x.float().reshape(*x.shape[:-1],-1,group)
    if not torch.isfinite(blocks).all():raise ValueError('Nonfinite activation')
    maximum=blocks.abs().amax(-1)
    # frexp returns mantissa [0.5,1), so floor(log2(max))=exponent-1.
    _,exponent=torch.frexp(maximum)
    shift=(exponent.to(torch.int32)-15).clamp_min(-149)
    scale=torch.ldexp(torch.ones_like(maximum),shift)
    safe=torch.where(maximum==0,torch.ones_like(scale),scale)
    q=torch.round(blocks/safe.unsqueeze(-1)).clamp(-32767,32767).to(torch.int16)
    return q,safe

def activation_reference(x):
    q,scale=quantize_activation(x)
    return (q.float()*scale.unsqueeze(-1)).reshape_as(x)

def pack_nibbles(q):
    q=q.to(torch.int16).reshape(-1)
    if q.numel()%2 or (q < -7).any() or (q>7).any():raise ValueError('Invalid signed W4')
    return ((q[::2]&15)|((q[1::2]&15)<<4)).to(torch.uint8)

def unpack_nibbles(packed):
    p=packed.to(torch.int16).reshape(-1)
    q=torch.stack((p&15,p>>4),-1).reshape(-1)
    return torch.where(q>=8,q-16,q).to(torch.int8)
