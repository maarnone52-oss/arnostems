"""Converte Spleeter (Deezer, licenza MIT) in Core ML per iPhone.

Ricostruisce le U-Net di Spleeter in PyTorch, carica i pesi originali di Deezer,
mette STFT, maschere e iSTFT dentro il modello (convoluzioni) e confronta il
risultato con lo Spleeter ufficiale.
"""
import sys
import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

NOME = sys.argv[1]          # 4stems | 5stems
OUT = sys.argv[2]
STEMS = {"4stems": ["vocals", "drums", "bass", "other"],
         "5stems": ["vocals", "piano", "drums", "bass", "other"]}[NOME]
N, HOP, T, FB = 4096, 1024, 512, 1024
L = T * HOP
EPS = 1e-10

# ---------- riferimento: Spleeter ufficiale ----------
from spleeter.separator import Separator
import tensorflow as tf

sr = 44100
rng = np.random.default_rng(0)
t = np.arange(L) / sr
mono = (0.3 * np.sin(2 * np.pi * 110 * t) + 0.2 * np.sin(2 * np.pi * 440 * t) * (np.sin(2 * np.pi * 2 * t) > 0)
        + 0.15 * np.sin(2 * np.pi * 220 * t) * np.exp(-((t % 0.5) * 8)) + 0.05 * rng.standard_normal(L))
wav = np.stack([mono, mono * 0.8 + 0.02 * rng.standard_normal(L)], 1).astype(np.float32)
sep = Separator(f"spleeter:{NOME}")
ref = sep.separate(wav)
print("Riferimento:", {k: v.shape for k, v in ref.items()})

ck = tf.train.latest_checkpoint(f"pretrained_models/{NOME}")
reader = tf.train.load_checkpoint(ck)
shapes = reader.get_variable_to_shape_map()
print("Variabili:", len(shapes))
for k in sorted(shapes)[:12]:
    print("  ", k, shapes[k])


def idx(name, base):
    s = name.split("/")[0]
    if s == base:
        return 0
    if s.startswith(base + "_") and s[len(base) + 1:].isdigit():
        return int(s[len(base) + 1:])
    return None


def get(base, i, var):
    n = base if i == 0 else f"{base}_{i}"
    return reader.get_tensor(f"{n}/{var}")


n_conv = len({idx(k, "conv2d") for k in shapes if idx(k, "conv2d") is not None})
n_dec = len({idx(k, "conv2d_transpose") for k in shapes if idx(k, "conv2d_transpose") is not None})
n_bn = len({idx(k, "batch_normalization") for k in shapes if idx(k, "batch_normalization") is not None})
print("conv", n_conv, "deconv", n_dec, "bn", n_bn)
assert n_conv == 7 * len(STEMS) and n_dec == 6 * len(STEMS) and n_bn == 12 * len(STEMS)


class UNet(nn.Module):
    def __init__(self, act_c, act_d, logit=False):
        super().__init__()
        self.logit = logit
        ch = [2, 16, 32, 64, 128, 256, 512]
        self.c = nn.ModuleList([nn.Conv2d(ch[i], ch[i + 1], 5, 2) for i in range(6)])
        self.cb = nn.ModuleList([nn.BatchNorm2d(ch[i + 1], eps=1e-3) for i in range(6)])
        dch = [(512, 256), (512, 128), (256, 64), (128, 32), (64, 16), (32, 1)]
        self.d = nn.ModuleList([nn.ConvTranspose2d(a, b, 5, 2) for a, b in dch])
        self.db = nn.ModuleList([nn.BatchNorm2d(b, eps=1e-3) for a, b in dch])
        self.last = nn.Conv2d(1, 2, 4, dilation=2)
        self.act_c, self.act_d = act_c, act_d

    def forward(self, x):
        convs = []
        h = x
        for i in range(6):
            c = self.c[i](F.pad(h, (1, 2, 1, 2)))
            convs.append(c)
            h = self.act_c(self.cb[i](c))
        h = convs[5]
        for i in range(6):
            u = self.d[i](h)[:, :, 1:-2, 1:-2]
            u = self.db[i](self.act_d(u))
            h = torch.cat([convs[4 - i], u], 1) if i < 5 else u
        m = self.last(F.pad(h, (3, 3, 3, 3)))
        return m if self.logit else torch.sigmoid(m) * x


def carica(net, s):
    for j in range(6):
        k = get("conv2d", 7 * s + j, "kernel")
        net.c[j].weight.data = torch.tensor(np.transpose(k, (3, 2, 0, 1)).copy())
        net.c[j].bias.data = torch.tensor(get("conv2d", 7 * s + j, "bias"))
    k = get("conv2d", 7 * s + 6, "kernel")
    assert k.shape == (4, 4, 1, 2), k.shape
    net.last.weight.data = torch.tensor(np.transpose(k, (3, 2, 0, 1)).copy())
    net.last.bias.data = torch.tensor(get("conv2d", 7 * s + 6, "bias"))
    for j in range(6):
        k = get("conv2d_transpose", 6 * s + j, "kernel")
        net.d[j].weight.data = torch.tensor(np.transpose(k, (3, 2, 0, 1)).copy())
        net.d[j].bias.data = torch.tensor(get("conv2d_transpose", 6 * s + j, "bias"))
    bns = list(net.cb) + list(net.db)
    for j, bn in enumerate(bns):
        b = 12 * s + j
        bn.weight.data = torch.tensor(get("batch_normalization", b, "gamma"))
        bn.bias.data = torch.tensor(get("batch_normalization", b, "beta"))
        bn.running_mean.data = torch.tensor(get("batch_normalization", b, "moving_mean"))
        bn.running_var.data = torch.tensor(get("batch_normalization", b, "moving_variance"))


# ---------- STFT / iSTFT come in tf.signal ----------
n = np.arange(N)
k = np.arange(N // 2 + 1)[:, None]
w = np.hanning(N + 1)[:-1]
ang = 2 * np.pi * k * n / N
WST = torch.tensor(np.concatenate([w * np.cos(ang), -w * np.sin(ang)], 0)[:, None, :], dtype=torch.float32)
c = np.full((N // 2 + 1, 1), 2.0); c[0] = 1; c[-1] = 1
den = sum(np.roll(w ** 2, j * HOP) for j in range(N // HOP))   # somma delle finestre sovrapposte
wi = w / den
WIS = torch.tensor(np.concatenate([c * wi * np.cos(ang), -c * wi * np.sin(ang)], 0)[:, None, :] / N, dtype=torch.float32)
FR = N // 2 + 1


class Completo(nn.Module):
    def __init__(self, nets, softmax=False, media=False):
        super().__init__()
        self.nets = nn.ModuleList(nets)
        self.softmax, self.media = softmax, media

    def forward(self, x):                      # (1, 2, L)
        xp = F.pad(x, (N, 0))[..., :(T - 1) * HOP + N]
        y = F.conv1d(xp.reshape(2, 1, -1), WST, stride=HOP)   # (2, 2*FR, T)
        re, im = y[:, :FR], y[:, FR:]
        mag = torch.sqrt(re * re + im * im + 1e-20)
        spec = mag[:, :FB, :].permute(0, 2, 1).unsqueeze(0)    # (1, 2, T, FB)
        outs = [m(spec) for m in self.nets]
        if self.softmax:   # "softmax_unet" (modello a 5 tracce)
            sm = torch.softmax(torch.stack(outs, 0), 0)
            outs = [sm[i] * spec for i in range(len(outs))]
        sq = [o * o for o in outs]
        tot = sq[0]
        for q in sq[1:]:
            tot = tot + q
        tot = tot + EPS
        res = []
        for q in sq:
            m = ((q + EPS / len(sq)) / tot)[0].permute(0, 2, 1)   # (2, FB, T)
            if self.media:
                m = torch.cat([m, m.mean(1, keepdim=True).expand(-1, FR - FB, -1)], 1)
            else:
                m = F.pad(m, (0, 0, 0, FR - FB))
            z = torch.cat([re * m, im * m], 1)
            wv = F.conv_transpose1d(z, WIS, stride=HOP)[:, 0, N:]  # (2, len)
            wv = F.pad(wv, (0, L - wv.shape[-1]))
            res.append(wv)
        return torch.stack(res, 0).unsqueeze(0)               # (1, S, 2, L)


x = torch.tensor(wav.T[None])
zona = slice(40000, L - 60000)
migliore = None
prove = []
for sm in ([True, False] if NOME == "5stems" else [False]):
    for med in [False, True]:
        for nome_a, ac, ad in [("elu/elu", F.elu, F.elu),
                               ("leaky/relu", lambda v: F.leaky_relu(v, 0.2), F.relu),
                               ("elu/relu", F.elu, F.relu),
                               ("leaky/elu", lambda v: F.leaky_relu(v, 0.2), F.elu)]:
            prove.append((sm, med, nome_a, ac, ad))
for sm, med, nome_a, ac, ad in prove:
    nets = []
    for s_ in range(len(STEMS)):
        u = UNet(ac, ad, logit=sm); carica(u, s_); u.eval(); nets.append(u)
    modello = Completo(nets, softmax=sm, media=med).eval()
    with torch.no_grad():
        out = modello(x)[0].numpy()
    err = max(np.abs(out[i, :, zona] - ref[nm].T[:, zona]).max() for i, nm in enumerate(STEMS))
    amp = np.mean([np.abs(ref[nm]).mean() for nm in STEMS])
    etichetta = f"{nome_a} softmax={sm} media={med}"
    print(f"Prova {etichetta}: errore max {err:.3e} (ampiezza media {amp:.3e})")
    if migliore is None or err < migliore[0]:
        migliore = (err, etichetta, modello)
    if err < 1e-3:
        break

err, nome_a, modello = migliore
print("Scelta:", nome_a, "errore", f"{err:.3e}")
assert err < 1e-3, "Il modello non coincide con Spleeter originale"

import coremltools as ct
traced = torch.jit.trace(modello, x, check_trace=False)
ml = ct.convert(traced,
                inputs=[ct.TensorType(name="mix", shape=(1, 2, L), dtype=np.float32)],
                outputs=[ct.TensorType(name="stems", dtype=np.float32)],
                minimum_deployment_target=ct.target.iOS17,
                compute_precision=ct.precision.FLOAT32,
                convert_to="mlprogram", skip_model_load=True)
ml.short_description = f"Spleeter {NOME} {STEMS} (Deezer, MIT) - ARNOSTEMS"
ml.save(OUT)
print("Salvato", OUT)
