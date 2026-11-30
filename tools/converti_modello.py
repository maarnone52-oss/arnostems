"""Converte Demucs (htdemucs, 4 tracce) in Core ML per iPhone.

La STFT/iSTFT (numeri complessi, non supportati da Core ML) viene sostituita
da convoluzioni equivalenti, così tutto il modello gira sul chip dell'iPhone.
Lo script verifica anche che il risultato coincida con il Demucs originale.
"""
import math
import sys
import numpy as np
import torch
import torch.nn.functional as F
import coremltools as ct
from demucs.pretrained import get_model
import demucs.htdemucs as H

torch.manual_seed(0)
NOME = sys.argv[1]            # htdemucs | htdemucs_6s | htdemucs_ft
OUT = sys.argv[2]
QUANT = len(sys.argv) > 3 and sys.argv[3] == "int8"

SOLO = None
if ":" in NOME:
    NOME, SOLO = NOME.split(":")[0], int(NOME.split(":")[1])
bag = get_model(NOME)
reti = list(bag.models) if hasattr(bag, "models") else [bag]
pesi = getattr(bag, "weights", None) or [[1.0] * len(reti[0].sources) for _ in reti]
if SOLO is not None:  # una sola rete dell'insieme (per risparmiare memoria sull'iPhone)
    reti = [reti[SOLO]]
    pesi = [[1.0] * len(reti[0].sources)]
for r in reti:
    r.eval()
model = reti[0]
print("Reti:", len(reti), "pesi:", pesi)
model_sources = list(model.sources)
print("Sorgenti:", model.sources, "samplerate", model.samplerate, "segment", model.segment)
L = int(model.segment * model.samplerate)
print("Lunghezza blocco:", L)

# Segnale di prova: un po' di "musica" sintetica
t = torch.arange(L) / model.samplerate
mix = (0.3 * torch.sin(2 * math.pi * 110 * t) + 0.2 * torch.sin(2 * math.pi * 440 * t)
       + 0.1 * torch.randn(L)).unsqueeze(0).repeat(2, 1).unsqueeze(0)
mix[:, 1] *= 0.8
class Insieme(torch.nn.Module):
    """Media pesata delle reti (per htdemucs_ft ogni rete cura una traccia)."""
    def __init__(self, reti, pesi):
        super().__init__()
        self.reti = torch.nn.ModuleList(reti)
        self.pesi = pesi
    def forward(self, x):
        S = len(self.pesi[0])
        tot = [0.0] * S
        uscite = []
        for r, w in zip(self.reti, self.pesi):
            if not any(w):
                continue
            out = r(x)
            uscite.append((out, w))
        res = []
        for s in range(S):
            acc = None
            for out, w in uscite:
                if w[s]:
                    v = out[:, s] * w[s]
                    acc = v if acc is None else acc + v
                    tot[s] += w[s]
            res.append(acc / tot[s])
        return torch.stack(res, 1)

model = Insieme(reti, pesi) if len(reti) > 1 else model
with torch.no_grad():
    ref = model(mix.clone())
print("Riferimento:", tuple(ref.shape))

# ---------- STFT / iSTFT con convoluzioni ----------
_cache = {}

def _kernels(n_fft):
    if n_fft in _cache:
        return _cache[n_fft]
    N = n_fft
    Fq = N // 2 + 1
    n = np.arange(N)
    k = np.arange(Fq)[:, None]
    w = np.hanning(N + 1)[:-1]  # finestra periodica (come torch.hann_window)
    ang = 2 * np.pi * k * n / N
    stft = np.concatenate([w * np.cos(ang), -w * np.sin(ang)], 0) / math.sqrt(N)
    c = np.full((Fq, 1), 2.0); c[0] = 1; c[-1] = 1
    istft = np.concatenate([c * w * np.cos(ang), -c * w * np.sin(ang)], 0) / math.sqrt(N)
    res = (torch.tensor(stft[:, None, :], dtype=torch.float32),
           torch.tensor(istft[:, None, :], dtype=torch.float32),
           w)
    _cache[n_fft] = res
    return res

def my_spectro(x, n_fft=512, hop_length=None, pad=0):
    assert pad == 0
    n_fft = int(n_fft)
    hop = int(hop_length or n_fft // 4)
    other = [int(v) for v in x.shape[:-1]]
    length = int(x.shape[-1])
    x = x.reshape(-1, 1, length)
    x = F.pad(x, (n_fft // 2, n_fft // 2), mode="reflect")
    W, _, _ = _kernels(n_fft)
    y = F.conv1d(x, W, stride=hop)
    return y.view(*other, 2, n_fft // 2 + 1, y.shape[-1])

def my_ispectro(z, hop_length=None, length=None, pad=0):
    assert pad == 0
    other = [int(v) for v in z.shape[:-3]]
    freqs, frames = int(z.shape[-2]), int(z.shape[-1])
    length = int(length)
    n_fft = 2 * freqs - 2
    hop = int(hop_length or n_fft // 4)
    _, Wi, w = _kernels(n_fft)
    y = F.conv_transpose1d(z.reshape(-1, 2 * freqs, frames), Wi, stride=hop)
    tot = (frames - 1) * hop + n_fft
    env = np.zeros(tot)
    for f in range(frames):
        env[f * hop: f * hop + n_fft] += w ** 2
    env = np.where(env > 1e-11, env, 1.0)
    y = y / torch.tensor(env, dtype=torch.float32)
    y = y[..., n_fft // 2: n_fft // 2 + length]
    return y.reshape(*other, length)

def my_magnitude(self, z):
    B, C, two, Fr, T = [int(v) for v in z.shape]
    return z.reshape(B, C * 2, Fr, T)

def my_mask(self, z, m):
    B, S, C, Fr, T = [int(v) for v in m.shape]
    return m.reshape(B * S, -1, 2, Fr, T)  # max 5 dimensioni per Core ML

H.spectro = my_spectro
H.ispectro = my_ispectro
for r in reti:
    r._magnitude = my_magnitude.__get__(r)
    r._mask = my_mask.__get__(r)

with torch.no_grad():
    test = model(mix.clone())
err = (test - ref).abs().max().item()
print(f"Differenza PyTorch con STFT a convoluzioni: {err:.2e}")

# Traccia SENZA no_grad, per evitare i percorsi "veloci" non convertibili
traced = torch.jit.trace(model, mix.clone(), check_trace=False)

mlmodel = ct.convert(
    traced,
    inputs=[ct.TensorType(name="mix", shape=(1, 2, L), dtype=np.float32)],
    outputs=[ct.TensorType(name="stems", dtype=np.float32)],
    minimum_deployment_target=ct.target.iOS17,
    compute_precision=ct.precision.FLOAT32,
    convert_to="mlprogram",
    skip_model_load=True,
)
if QUANT:
    from coremltools.optimize.coreml import (OpLinearQuantizerConfig, OptimizationConfig,
                                             linear_quantize_weights)
    # Comprime a 8 bit i pesi della rete, ma NON le matrici della STFT
    esclusi = {}
    for f in mlmodel._mil_program.functions.values():
        for op in f.operations:
            if op.op_type == "const" and op.outputs[0].val is not None \
                    and tuple(op.outputs[0].shape)[-1:] == (4096,) and op.outputs[0].shape[0] >= 4000:
                esclusi[op.name] = None
    print("Costanti STFT escluse dalla compressione:", len(esclusi))
    cfg = OptimizationConfig(global_config=OpLinearQuantizerConfig(mode="linear_symmetric", weight_threshold=2048),
                             op_name_configs=esclusi)
    mlmodel = linear_quantize_weights(mlmodel, cfg)
mlmodel.short_description = f"{NOME} {model_sources} - ARNOSTEMS"
mlmodel.save(OUT)
print("Salvato", OUT)

np.save(OUT + ".mix.npy", mix.numpy())
np.save(OUT + ".ref.npy", ref.numpy())
