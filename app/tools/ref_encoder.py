"""Reference numpy implementation of the tajweed-v2 network (Whisper-base encoder + phoneme CTC head), straight
from model.safetensors. It is the spec the Swift engine is checked against; it is itself checked against ONNX fp32."""
import json, struct, sys, numpy as np
from math import erf, sqrt

def load(path):
    f = open(path, "rb"); n = struct.unpack("<Q", f.read(8))[0]; h = json.loads(f.read(n)); base = 8 + n
    raw = open(path, "rb").read()
    W = {}
    for k, v in h.items():
        if k == "__metadata__": continue
        a, b = v["data_offsets"]
        W[k] = np.frombuffer(raw[base + a: base + b], np.float32).reshape(v["shape"])
    return W

_ERF = np.frompyfunc(erf, 1, 1)
def gelu(x):  # exact (erf) GELU, as torch's default
    return (x * 0.5 * (1 + _ERF(x / sqrt(2)).astype(np.float64))).astype(np.float32)

def ln(x, g, b, eps=1e-5):
    m = x.mean(-1, keepdims=True); v = ((x - m) ** 2).mean(-1, keepdims=True)
    return (x - m) / np.sqrt(v + eps) * g + b

def conv1d(x, w, b, stride=1):  # x [C,T], w [O,C,3], pad 1
    C, T = x.shape; xp = np.pad(x, ((0, 0), (1, 1)))
    To = (T + 2 - 3) // stride + 1
    cols = np.stack([xp[:, k: k + stride * (To - 1) + 1: stride] for k in range(3)], 1)  # [C,3,To]
    return np.einsum("ock,ckt->ot", w, cols) + b[:, None]

def forward(W, mel, riwaya=0, erf_fn=None):
    g = erf_fn or gelu
    x = g(conv1d(mel, W["enc.conv1.weight"], W["enc.conv1.bias"]))
    x = g(conv1d(x, W["enc.conv2.weight"], W["enc.conv2.bias"], 2)).T  # [T,512]
    T = x.shape[0]
    x = x + W["enc.embed_positions.weight"][:T] + W["riwaya.weight"][riwaya]
    for i in range(6):
        p = f"enc.layers.{i}."
        h = ln(x, W[p + "self_attn_layer_norm.weight"], W[p + "self_attn_layer_norm.bias"])
        q = (h @ W[p + "self_attn.q_proj.weight"].T + W[p + "self_attn.q_proj.bias"]) * 64 ** -0.5
        k = h @ W[p + "self_attn.k_proj.weight"].T
        v = h @ W[p + "self_attn.v_proj.weight"].T + W[p + "self_attn.v_proj.bias"]
        q, k, v = (z.reshape(T, 8, 64).transpose(1, 0, 2) for z in (q, k, v))
        s = q @ k.transpose(0, 2, 1); s = np.exp(s - s.max(-1, keepdims=True)); s /= s.sum(-1, keepdims=True)
        a = (s @ v).transpose(1, 0, 2).reshape(T, 512)
        x = x + a @ W[p + "self_attn.out_proj.weight"].T + W[p + "self_attn.out_proj.bias"]
        h = ln(x, W[p + "final_layer_norm.weight"], W[p + "final_layer_norm.bias"])
        h = g(h @ W[p + "fc1.weight"].T + W[p + "fc1.bias"])
        x = x + h @ W[p + "fc2.weight"].T + W[p + "fc2.bias"]
    x = ln(x, W["enc.layer_norm.weight"], W["enc.layer_norm.bias"])
    z = x @ W["heads.phonemes.weight"].T + W["heads.phonemes.bias"]
    z = z - z.max(-1, keepdims=True)
    return z - np.log(np.exp(z).sum(-1, keepdims=True))
