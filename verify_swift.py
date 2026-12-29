"""Compare native iPad pixels to direct spectral integration. Standard library only."""
from itertools import product
from math import exp, log10
from pathlib import Path
import json
import sys

FILMS = ("kodak_portra_400", "kodak_ektar_100", "fujifilm_pro_400h", "ilford_hp5_plus_400")
LEVELS = (0, 22, 47, 82, 119, 164, 213, 255)
PATCHES = [(i, i, i) for i in range(256)] + list(product(LEVELS, repeat=3))
DATA = Path(__file__).resolve().parent / "Emulsion.swiftpm" / "FilmData"


def spectrum(rgb):
    def decode(x):
        v = x / 255
        return v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4
    linear = [decode(x) for x in rgb]
    for nm in range(380, 781, 5):
        b = [exp(-.5 * ((nm - center) / 26) ** 2) for center in (620, 535, 430)]
        yield sum(x * weight for x, weight in zip(linear, b)) / sum(b)


def oracle(name, inputs):
    p = json.loads((DATA / (name + ".json")).read_text(encoding="utf-8"))
    mono = name == "ilford_hp5_plus_400"
    s = p["sensitivity"] if mono else [[10 ** x for x in row] for row in p["logSensitivity"]]
    weights = []
    curves = []
    for col, line in zip(zip(*s), zip(*p["density"])):
        weights.append([x * (.5 if i in (0, 80) else 1) for i, x in enumerate(col)])
        curves.append([max(line[:i+1]) for i in range(256)])
    slopes = [1.54] if mono else [1.76, 1.87, 1.57]

    def channel(exposure, curve, slope):
        def reading(x):
            t = (min(4, max(-3, x)) + 3) * 255 / 7
            j = min(254, int(t))
            density = (j+1-t) * curve[j] + (t-j) * curve[j+1]
            return 10 ** ((density - curve[0]) * slope) - 1
        v = .003 + .177 * reading(log10(max(1e-8, exposure) / .18)) / reading(0)
        y = 12.92*v if v <= .0031308 else 1.055*v**(1/2.4)-.055
        if y > .91:
            y = 1 - .09**2 / (.09 + y - .91)
        return round(y * 255)

    for ev in range(-2, 3):
        for row in inputs:
            values = []
            for w, d, k in zip(weights, curves, slopes):
                level = sum(i*j for i, j in zip(row, w)) / sum(w)
                values.append(channel(level * 2**ev, d, k))
            yield from (values * 3 if mono else values)


def verify(raw, source='Swift'):
    size = 5 * len(PATCHES) * 3
    if len(raw) != size * len(FILMS):
        raise ValueError(f"Unexpected simulator output size {len(raw)}")
    spectra = [list(spectrum(p)) for p in PATCHES]
    for i, name in enumerate(FILMS):
        ref = bytes(oracle(name, spectra))
        out = raw[i*size:(i+1)*size]
        if len(ref) != len(out):
            raise ValueError(f"{name} size mismatch")
        errors = [abs(a-b) for a,b in zip(ref, out)]
        worst = max(errors)
        print(f"{name}: {size//3} RGB pixels, max absolute channel error {worst}, "
              f"{sum(x != 0 for x in errors)} nonidentical channels")
        if worst > 1:
            stop, sub = divmod(errors.index(worst), 3*len(PATCHES))
            offset = errors.index(worst) // 3 * 3
            raise ValueError((name, stop-2, PATCHES[sub//3], list(ref[offset:offset+3]), list(out[offset:offset+3])))
    print(f"Verified 15,360 {source} pixels at five exposures against direct 81-point integration.")


if __name__ == "__main__":
    verify(Path(sys.argv[1]).read_bytes())
