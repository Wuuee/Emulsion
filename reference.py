"""Experimental positive preview, not a calibrated film or scanner model."""
from time import perf_counter
from statistics import median
import json
import numpy as np
from probe import ROOT, weights

STOCKS = ("kodak_portra_400", "kodak_gold_200", "kodak_vision3_500t", "studio")


def model(stock, shift=0, green=0, blue=0):
    wl = np.arange(380, 781, 5)[:, None]
    def gaussian(centers, width):
        return np.exp(-0.5*((wl - centers)/width)**2)
    # Partition of unity makes neutral RGB a flat spectrum.
    basis = gaussian([620, 535, 450], 42)
    basis /= basis.sum(axis=1, keepdims=True)
    if stock == "studio":
        sens = gaussian([620 + shift, 535 + green, 450 + blue], 29)
        def curve(x):
            return 2 / (1 + np.exp(-1.6*x))
    else:
        data = json.loads((ROOT / (stock+".json")).read_text(encoding="utf8"))["data"]
        np.testing.assert_array_equal(data["wavelengths"], wl[:, 0])
        sens = 10**np.asarray(data["log_sensitivity"], float)
        axis = np.asarray(data["log_exposure"])
        density = np.asarray(data["density_curves"])
        assert np.all(np.diff(axis)>0) and np.isfinite(density).all()
        def curve(x):
            return np.stack([np.interp(x[..., i], axis, density[:, i])
                             for i in range(3)], axis=-1)
    w = weights(sens, 1)
    mid = curve(np.zeros(3))
    def tone(exposure):
        # Map density difference to positive linear brightness, anchor 18% gray.
        d = curve(np.log10(np.maximum(exposure, 1e-8)/.18))
        linear = np.clip(.18*10**(1.3*(d-mid)), 0, 1)
        return np.where(linear <= .0031308, 12.92*linear, 1.055*linear**(1/2.4)-.055)
    return basis, w, tone


def bake(tone, ev, size):
    u = np.linspace(0, 1, size)[:, None]
    return tone(np.repeat(u*u, 3, axis=1)*2**ev).astype(np.float32)


def lookup(table, x):
    t = np.sqrt(np.clip(x, 0, 1))*(len(table)-1)
    i = np.minimum(t.astype(int), len(table)-2)
    c = np.arange(3)
    return table[i,c]+(t-i)*(table[i+1,c]-table[i,c])


def ms(fn):
    times = []
    for _ in range(5):
        start = perf_counter()
        fn()
        times.append((perf_counter()-start)*1000)
    return median(times)


def check(stock, shift=0):
    b, w, tone = model(stock, shift)
    m = b.T @ w
    rng = np.random.default_rng(42)
    rgb = np.vstack([rng.random((16384,3))**2, np.eye(3),
                     np.repeat(np.geomspace(1e-9, 1, 4096)[:,None], 3, axis=1),
                     np.zeros(3), np.full(3,.18)])
    x = rgb @ m
    np.testing.assert_allclose((rgb @ b.T) @ w, x, atol=1e-12)
    np.testing.assert_allclose(x[-1], .18)
    xs = rgb.astype('f') @ m.astype('f')
    for size in (65, 257, 1025):
        errors = []
        for ev in range(-2,3):
            ref = tone(x*2**ev)
            approx = lookup(bake(tone, ev, size), xs)
            errors.append(abs(approx-ref)*255)
        err = np.stack(errors)
        print(stock, shift, size, 'p95/max code values %.5f %.5f' %
              (np.percentile(err,95), err.max()))
        if size == 1025:
            assert np.isfinite(err).all() and err.max() < 1
    table = bake(tone, 0, 1025)
    print("ms bake/direct tone/lookup", *(round(ms(f),3) for f in
          (lambda:bake(tone,0,1025),lambda:tone(x),lambda:lookup(table,xs))))


if __name__ == "__main__":
    for name in STOCKS:
        check(name)
    for delta in (-50,50):
        check("studio",delta)
