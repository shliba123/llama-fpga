"""Independent FP32 Qwen3.5-0.8B full-attention prefill reference."""
import torch


def full_attention(x, weights, cos, sin, mask=None, kv_fp16=False, eps=1e-6):
    if x.dtype != torch.float32:
        raise ValueError('Initial full attention reference requires FP32')
    linear = torch.nn.functional.linear
    batch, length, _ = x.shape
    q, gate = linear(x, weights['q_proj.weight']).reshape(batch, length, 8, 512).chunk(2, -1)
    k = linear(x, weights['k_proj.weight']).reshape(batch, length, 2, 256)
    v = linear(x, weights['v_proj.weight']).reshape(batch, length, 2, 256).transpose(1, 2)
    def norm(value, gamma):
        return value * torch.rsqrt(value.square().mean(-1, keepdim=True)+eps) * (1+gamma)
    q = norm(q, weights['q_norm.weight']).transpose(1, 2)
    k = norm(k, weights['k_norm.weight']).transpose(1, 2)
    def rotate(value):
        part = value[..., :cos.shape[-1]]
        left, right = part.chunk(2, -1)
        rotated = part*cos[:, None] + torch.cat((-right, left), -1)*sin[:, None]
        return torch.cat((rotated, value[..., cos.shape[-1]:]), -1)
    q, k = rotate(q), rotate(k)
    if kv_fp16:
        k, v = k.half().float(), v.half().float()
    scores = torch.matmul(q, k.repeat_interleave(4, dim=1).transpose(-2, -1)) * (256**-0.5)
    if mask is None:
        causal = torch.ones(length, length, device=x.device, dtype=torch.bool).triu(1)
        scores = scores.masked_fill(causal, torch.finfo(scores.dtype).min)
    else:
        scores = scores + mask
    probabilities = scores.softmax(-1)
    attended = torch.matmul(probabilities, v.repeat_interleave(4, dim=1)).transpose(1, 2)
    attended = attended.reshape(batch, length, 2048) * gate.reshape(batch, length, 2048).sigmoid()
    return linear(attended, weights['o_proj.weight']), k, v
