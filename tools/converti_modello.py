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
OUT = sys.argv[1] if len(sys.argv) > 1 else "HTDemucs.mlpackage"

bag = get_model("htdemucs")
model = bag.models[0] if hasattr(bag, "models") else bag
model.eval()
print("Sorgenti:", model.sources, "samplerate", model.samplerate, "segment", model.segment)
L = int(model.segment * model.samplerate)
print("Lunghezza blocco:", L)

# Segnale di prova: un po' di "musica" sintetica
t = torch.arange(L) / model.samplerate
mix = (0.3 * torch.sin(2 * math.pi * 110 * t) + 0.2 * torch.sin(2 * math.pi * 440 * t)
       + 0.1 * torch.randn(L)).unsqueeze(0).repeat(2, 1).unsqueeze(0)
mix[:, 1] *= 0.8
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
model._magnitude = my_magnitude.__get__(model)
model._mask = my_mask.__get__(model)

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
    compute_precision=ct.precision.FLOAT16,
    convert_to="mlprogram",
)
mlmodel.short_description = "HTDemucs 4 tracce (drums, bass, other, vocals) - ARNOSTEMS"
mlmodel.save(OUT)
print("Salvato", OUT)

try:
    pred = mlmodel.predict({"mix": mix.numpy()})["stems"]
    d = np.abs(pred - ref.numpy())
    print(f"Core ML vs originale: max {d.max():.3e}, medio {d.mean():.3e}, "
          f"ampiezza riferimento {np.abs(ref.numpy()).mean():.3e}")
except Exception as e:  # la verifica non deve bloccare
    print("Verifica Core ML non eseguita:", e)
