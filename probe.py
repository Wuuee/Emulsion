"""Probe relative film exposure only. Python + NumPy, no profile redistribution."""
import json
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parents[1] / "2.0.0/host/engine/profiles"


def weights(sensitivity, step):
    # Trapezoidal quadrature with equal-energy white normalization.
    w = sensitivity[::step].copy()
    w[[0, -1]] *= 0.5
    return w / w.sum(axis=0)


def probe(stock):
    data = json.loads((ROOT / (stock + ".json")).read_text(encoding="utf8"))["data"]
    wl = np.asarray(data["wavelengths"])
    s = np.nan_to_num(10.0 ** np.array(data["log_sensitivity"], float), nan=0)
    assert s.shape == (81, 3) and np.array_equal(wl, np.arange(380, 781, 5))
    full = weights(s, 1)
    def gaussian(center, width):
        return np.exp(-0.5 * ((wl - center) / width)**2)
    basis = np.stack([gaussian(c, 45) for c in (610, 540, 450)])
    coeff = np.random.default_rng(42).random((1000, 3))
    broad = coeff @ basis
    narrow = np.stack([0.01 + gaussian(c, 6) for c in range(410, 691)])
    print(stock, "absolute exposure error (EV), p95 / max across all channels")
    for name, spectra in [("broad", broad), ("narrow", narrow)]:
        ref = spectra @ full
        for step in (2, 4):
            w = weights(s, step)
            np.testing.assert_allclose(w.sum(axis=0), 1)
            error = np.abs(np.log2((spectra[:, ::step] @ w) / ref))
            print(name, len(w), "%.5f / %.5f" % (np.percentile(error, 95), error.max()))
    # Exact only within this chosen linear basis. Coefficients are NOT sRGB.
    projected = basis @ full
    np.testing.assert_allclose(coeff @ projected, broad @ full, rtol=1e-12)
    print("basis projection max absolute difference", abs(coeff @ projected - broad @ full).max())


if __name__ == "__main__":
    for stock in ("kodak_portra_400", "kodak_gold_200", "kodak_vision3_500t"):
        probe(stock)
