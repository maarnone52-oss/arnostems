import sys, numpy as np, coremltools as ct
m = ct.models.MLModel(sys.argv[1], compute_units=ct.ComputeUnit.CPU_AND_GPU)
mix = np.load("prova_mix.npy"); ref = np.load("prova_ref.npy")
pred = m.predict({"mix": mix})["stems"]
d = np.abs(pred - ref)
print(f"Core ML vs originale: max {d.max():.3e}, medio {d.mean():.3e}, ampiezza {np.abs(ref).mean():.3e}")
