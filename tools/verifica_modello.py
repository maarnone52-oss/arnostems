import sys, numpy as np, coremltools as ct
m = ct.models.MLModel(sys.argv[1], compute_units=ct.ComputeUnit.CPU_ONLY)
mix = np.load(sys.argv[1] + ".mix.npy"); ref = np.load(sys.argv[1] + ".ref.npy")
pred = m.predict({"mix": mix})["stems"]
d = np.abs(pred - ref)
print(f"Core ML vs originale ({sys.argv[1]}): max {d.max():.3e}, medio {d.mean():.3e}, ampiezza {np.abs(ref).mean():.3e}")
