"""Compare native iPad pixels to direct spectral integration. Standard library only."""
from itertools import product
from math import exp, log10
from pathlib import Path
import json
import sys

FILMS = ("kodak_portra_400", "kodak_ektar_100", "fujifilm_pro_400h", "kodak_gold_200", "ilford_hp5_plus_400")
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
    print(f"Verified {len(raw)//3:,} {source} pixels at five exposures against direct 81-point integration.")


MODES = ("proof", "neutral")
COLORS = tuple(name for name in FILMS if name != "ilford_hp5_plus_400")
ORACLE = Path(__file__).resolve().parent / "tests/print-oracle.rgb"


def verify_assets():
    from hashlib import sha256
    item = json.loads((DATA / "print.json").read_text(encoding="utf-8"))
    if (item["edge"], item["limit"], item["logK"], item["paper"], item["share"]) != (
            49, 16, 64, "kodak_portra_endura", {"proof": .25, "neutral": 0.}):
        raise ValueError("Unsupported optical print parameters")
    sizes = {f"{name}_{mode}.bin": 49**3*6 for name in COLORS for mode in MODES}
    sizes["sdr.bin"] = 4097*4
    if set(sizes) != set(item["sha256"]):
        raise ValueError("Missing print assets")
    for filename, size in sizes.items():
        raw = (DATA / filename).read_bytes()
        if len(raw) != size or sha256(raw).hexdigest() != item["sha256"][filename]:
            raise ValueError(f"Damaged or swapped asset {filename}")
    fixture = ORACLE.read_bytes()
    if len(fixture) != len(MODES)*len(COLORS)*5*len(PATCHES)*3 or sha256(fixture).hexdigest() != item["oracleSHA256"]:
        raise ValueError("Damaged direct-reference samples")
    print(f"Verified {len(MODES)*len(COLORS)} spectral print LUTs, SDR curve and independent forward fixture at {item['upstream']}.")
    return fixture


def verify_print(raw, source="Swift"):
    ref = verify_assets()
    if len(raw) != len(ref):
        raise ValueError(f"Invalid spectral output length {len(raw)}")
    width = len(PATCHES)*3
    total = 0
    for block, (mode, name) in enumerate(product(MODES, COLORS)):
        start = block*5*width
        region = slice(start, start+5*width)
        delta = [abs(a-b) for a,b in zip(raw[region], ref[region])]
        worst, mean = max(delta), sum(delta)/len(delta)
        p99 = sorted(delta)[99*len(delta)//100]
        total += sum(delta)
        print(f"{mode:7s} {name:19s} max {worst}, p99 {p99}, mean {mean:.4f}/255")
        if worst > 2 or p99 > 1 or mean > .16:
            k = delta.index(worst)
            ev, ix = divmod(k, width)
            raise ValueError((name, mode, ev-2, PATCHES[ix//3], ref[start+k], raw[start+k]))
        gray = raw[start+2*width:start+2*width+768]
        for c in range(3):
            channel = gray[c::3]
            if list(channel) != sorted(channel) or channel[0] == 0 or channel[-1] == 255:
                raise ValueError(f"Nonmonotonic or clipped {name} gray channel")
        for start_code, bound in [(0, 28), (224, 31)]:
            count = len({gray[i*3:i*3+3] for i in range(start_code, start_code+32)})
            if count < bound:
                raise ValueError((mode, name, start_code, count))
    print(f"Verified {len(raw)//3:,} {source} print pixels across five stops, "
          f"mean absolute channel error {total/len(raw):.5f}/255 against direct spektrafilm samples.")


if __name__ == "__main__":
    if sys.argv[1:] == ["--assets"]:
        verify_assets()
    else:
        verify(Path(sys.argv[1]).read_bytes())
        if len(sys.argv) > 2:
            verify_print(Path(sys.argv[2]).read_bytes())
