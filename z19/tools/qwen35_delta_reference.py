"""Token-serial golden operations for the Qwen3.5 FPGA port (not hardware).

Keep recurrent state in FP32. Normalization before promotion deliberately
matches the pinned Transformers 5.12.1 fallback, including low precision casts.
"""
import torch


def delta_sequence(q, k, v, decay_log, beta, state=None):
    """Inputs [batch,time,head,dim]; scalar gates [batch,time,head]."""
    dtype = q.dtype
    q, k = q.contiguous(), k.contiguous()
    q = q * torch.rsqrt((q * q).sum(-1, keepdim=True) + 1e-6)
    k = k * torch.rsqrt((k * k).sum(-1, keepdim=True) + 1e-6)
    q, k, v = q.float(), k.float(), v.float()
    q = q * (q.shape[-1] ** -0.5)
    if state is None:
        state = torch.zeros(q.shape[0], q.shape[2], q.shape[3], v.shape[3],
                            dtype=torch.float32, device=q.device)
    else:
        state = state.float().clone()
    outputs = []
    for t in range(q.shape[1]):
        state = state * decay_log[:, t].float().exp()[..., None, None]
        predicted = (state * k[:, t, :, :, None]).sum(-2)
        correction = (v[:, t] - predicted) * beta[:, t].float()[..., None]
        state = state + k[:, t, :, :, None] * correction[..., None, :]
        outputs.append((state * q[:, t, :, :, None]).sum(-2))
    return torch.stack(outputs, dim=1).to(dtype), state


def causal_conv_step(x, weight, state):
    """One token, x [B,C], depthwise weights [C,K], state [B,C,K]."""
    updated = torch.cat((state[..., 1:], x[..., None]), dim=-1)
    out = torch.nn.functional.silu((updated * weight[None]).sum(-1))
    return out, updated


def linear_attention_step(x, weights, conv_state=None, recurrent_state=None, eps=1e-6):
    """Independent FP32 Gated DeltaNet step for 0.8B geometry.

    x [batch,1024]; weights are a layer's linear_attn state_dict. This first
    golden implementation deliberately rejects low precision input/weights.
    """
    if x.dtype != torch.float32 or any(w.dtype != torch.float32 for w in weights.values()):
        raise ValueError('Full layer golden reference requires FP32')
    linear = torch.nn.functional.linear
    mixed = linear(x, weights['in_proj_qkv.weight'])
    if conv_state is None:
        conv_state = torch.zeros(x.shape[0], 6144, 4, dtype=x.dtype, device=x.device)
    filtered, conv_state = causal_conv_step(mixed, weights['conv1d.weight'][:, 0], conv_state)
    q, k, v = [part.reshape(x.shape[0], 1, 16, 128) for part in filtered.split(2048, -1)]
    a = linear(x, weights['in_proj_a.weight'])
    beta = linear(x, weights['in_proj_b.weight']).sigmoid()
    decay = -weights['A_log'].exp() * torch.nn.functional.softplus(a + weights['dt_bias'])
    attended, recurrent_state = delta_sequence(q, k, v, decay[:, None], beta[:, None], recurrent_state)
    attended = attended[:, 0]
    normalized = attended * torch.rsqrt(attended.square().mean(-1, keepdim=True) + eps)
    normalized = normalized * weights['norm.weight']
    z = linear(x, weights['in_proj_z.weight']).reshape_as(normalized)
    gated = normalized * torch.nn.functional.silu(z)
    output = linear(gated.flatten(1), weights['out_proj.weight'])
    return output, conv_state, recurrent_state
