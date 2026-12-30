"""Emulsion 1.2 desktop and test reader for the shipped CC BY-SA print tables.

Same nominal sRGB, SDR mapping, exposure and tetrahedral interpolation as the
iPad renderer. Spatial effects and manual finish controls are iPad features.
"""
from functools import lru_cache
from hashlib import sha256
import json
from pathlib import Path

import numpy as np

DATA = Path(__file__).resolve().parent / "Emulsion.swiftpm" / "FilmData"
COLORS = ("kodak_portra_400", "kodak_ektar_100", "fujifilm_pro_400h", "kodak_gold_200")
MODES = ("proof", "neutral")
EDGE = 49
Y = np.array([.2126, .7152, .0722])


@lru_cache(maxsize=len(COLORS)*len(MODES) + 1)
def table(filename):
    spec = json.loads((DATA / "print.json").read_text(encoding="utf-8"))
    if (spec["edge"], spec["logK"], spec["limit"], spec["paper"]) != (EDGE, 64, 16, "kodak_portra_endura"):
        raise ValueError("Unsupported print table")
    raw = (DATA / filename).read_bytes()
    if sha256(raw).hexdigest() != spec["sha256"][filename]:
        raise ValueError("Damaged print asset " + filename)
    if filename == "sdr.bin":
        t = np.frombuffer(raw, dtype="<f4").astype(float)
        if t.shape != (4097,) or t[0] != 0 or not np.isclose(t[-1], 1) or not (np.diff(t) >= 0).all():
            raise ValueError("Invalid tone shaper")
    else:
        t = np.frombuffer(raw, dtype="<u2").reshape(EDGE**3, 3) / 65535.
    t.flags.writeable = False
    return t


def prepare(source):
    a = source.astype(float)/255
    linear = np.where(a <= .04045, a/12.92, ((a+.055)/1.055)**2.4)
    y = linear @ Y
    t = np.clip(linear.max(axis=1)*255*12.92/8, 0, 1)
    chroma = (t*t*(3-2*t))[:, None]
    toe = y[:, None] + chroma*(linear-y[:, None])
    scene = np.interp(np.sqrt(y)*4096, np.arange(4097), table("sdr.bin"))
    return toe * (scene/np.maximum(1.e-9, y))[:, None]


def interpolate(cube, scene):
    axes = np.log1p(64*np.clip(scene, 0, 16)) * ((EDGE-1)/np.log(1025))
    cell = axes.astype(np.int64).clip(0, EDGE-2)
    f = axes - cell
    order = np.argsort(-f, axis=1)
    weights = np.take_along_axis(f, order, axis=1)
    steps = np.array([EDGE**2, EDGE, 1])
    base = cell @ steps
    indices = np.column_stack((base, base[:, None] + np.cumsum(steps[order], axis=1)))
    barycentric = -np.diff(weights, axis=1, prepend=1., append=0.)
    return np.einsum("ij,ijk->ik", barycentric, cube[indices])


def print_rgb(source, stock, mode="proof", ev=0):
    if stock not in COLORS or mode not in MODES or not -2 <= ev <= 2:
        raise ValueError("Unsupported print or exposure")
    if source.dtype != np.uint8 or source.shape[-1] != 3:
        raise ValueError("Expected sRGB8")
    cube = table(stock + "_" + mode + ".bin")
    pixels = source.reshape(-1, 3)
    result = np.empty_like(pixels)
    for start in range(0, len(pixels), 65536):
        region = slice(start, start + 65536)
        sampled = interpolate(cube, prepare(pixels[region])*2.**ev)
        result[region] = np.floor(255*sampled + .5).clip(0, 255).astype("uint8")
    return result.reshape(source.shape)
