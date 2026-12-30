# SPDX-License-Identifier: GPL-3.0-only
"""Offline, optional spektrafilm client. No photograph inputs. See PRINT.md.

Run from the repository root with a pinned, separate spektrafilm environment.
The resulting tables and sampled fixtures are CC BY-SA 4.0, derived from
spektrafilm by Andrea Volpato. See FilmData/CHANGELOG.txt for modifications.
"""
from hashlib import sha256, sha1
from itertools import product
from pathlib import Path
import json

import numpy as np
import spektrafilm as sf
from spektrafilm.runtime.pipeline import SimulationPipeline


ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "Emulsion.swiftpm" / "FilmData"
SOURCE = Path(sf.__file__).resolve().parent / "data"
REV = "3bb2c2d2801ff68b92019cf1dbcbb133d60832bc"
REFERENCE_FILMS = ("kodak_portra_400", "kodak_ektar_100", "fujifilm_pro_400h")
# Anchor both SDR and proof filtration to the shipped 1.2 reference.
# Adding a stock must not change the rendering of existing projects.
FILMS = REFERENCE_FILMS + ("kodak_gold_200",)
PAPER = "kodak_portra_endura"
SOURCE_HASHES = {
    "profiles/kodak_gold_200.json": "aa8a0c1c7851fface3752f968cdf6c6d74a26fc9756a4460d3155d2382506b7c",
    "profiles/kodak_portra_400.json": "b5cdc73dbec8f462f488bca70bedf23fd13ce79969c0457e8ac2a2565d92bf5d",
    "profiles/kodak_ektar_100.json": "60acbd46c75005771569eafb97f534a4495e9d4e1e9c1e419b90cea2676ec7cf",
    "profiles/fujifilm_pro_400h.json": "da1be731ab79fb5535c43042494fa7298c942179abb68270b928aa012c629b31",
    "profiles/kodak_portra_endura.json": "e3bb6069e02d088d8080d38ce28035816038f62786e2aff9176bf4aeeb4820a0",
    "filters/neutral_print_filters.json": "8bbf8d8db76aecdc9e94bc0b1e31f3329553eeda56d210ab36294fa5e4bf3b13",
    "luts/spectral_upsampling/irradiance_xy_tc.npy": "52f90c724811f5fab80769f8548bf24d08a521eb09e65ab6e016893258d2a783",
    "luts/spectral_upsampling/hanatos_irradiance_xy_coeffs_250304.lut":
        "6bfb031761bd5a68975030d61426351a58bd15a3254ff42f384e09d7d3d1e40f",
}
Y = np.array([.2126, .7152, .0722])
MODES = {"proof": .25, "neutral": 0.}
EDGE, LOG_K, LIMIT = 49, 64, 16


def config(name):
    p = sf.init_params(name, PAPER)
    p.io.input_color_space = p.io.output_color_space = "sRGB"
    p.io.input_cctf_decoding = False  # input to the cube is already linear
    p.io.output_cctf_encoding = True
    p.settings.rgb_to_raw_method = "hanatos2025"
    p.settings.use_enlarger_lut = p.settings.use_scanner_lut = False
    p.debug.lut_mode = True
    p = sf.digest_params(p)
    if (p.enlarger.illuminant != "TH-KG3" or p.enlarger.c_filter_neutral != 0
            or p.camera.auto_exposure or p.enlarger.print_exposure_compensation
            or p.enlarger.print_exposure != 1 or not p.film_render.dir_couplers.active
            or p.io.output_gamut_compress.algorithm != "cam16ucs"):
        raise ValueError("Unexpected spektrafilm settings")
    return p


def neutral_my(name):
    light = config(name).enlarger
    return np.array([light.m_filter_neutral, light.y_filter_neutral])


def simulate(pipe, x):
    blocks = []
    for i in range(0, len(x), 8192):
        samples = x[i:i+8192]
        padded = np.pad(samples, [(0, (-len(samples)) % 64), (0, 0)], mode="edge")
        frame = pipe.process(padded.reshape(-1, 64, 3))
        blocks.append(frame.reshape(-1, 3)[:len(samples)])
    rgb = np.concatenate(blocks)
    if not np.isfinite(rgb).all():
        raise ValueError("Non-finite reference output")
    return rgb


def linear(v):
    return np.where(v <= .04045, v / 12.92, ((v + .055) / 1.055)**2.4)


def encode(v):
    return np.where(v <= .0031308, 12.92*v, 1.055*v**(1/2.4) - .055)


def reference_gray():
    t = np.r_[0., np.geomspace(1e-6, LIMIT, 4095)]
    ramps = [simulate(SimulationPipeline(config(n)), np.tile(t[:, None], (1, 3))) for n in REFERENCE_FILMS]
    return t, np.maximum.accumulate(np.mean(ramps, axis=0) @ Y)


def shaper(luma, ref):
    # A single SDR inverse tone approximation anchored to the original trio for every print.
    # Fit black, 18.4% display middle gray and the scan at unit exposure.
    axis, gray = ref
    peak = gray[-1]
    black = linear(gray[0] / peak)
    white = linear(np.interp(1., axis, gray) / peak)
    mid = .184
    b = (white - black - (mid - black)/mid) / (1 - mid)
    a = white - black - b
    target = black + luma * (a + b*luma)
    return np.where(luma <= 0, 0., np.interp(encode(target)*peak, gray, axis))


def preprocess(x, ref):
    y = x @ Y
    gain = shaper(y, ref) / np.maximum(y, 1.e-9)
    # Fade RGB quantisation noise below eight encoded levels. Keep luminance.
    t = np.minimum(1., x.max(axis=1) * (255. * 12.92 / 8.))
    mix = (t*t*(3. - 2.*t))[:, None]
    return (y[:, None] + (x-y[:, None])*mix) * gain[:, None]


def output(pipe, x, ref):
    # A shared encoded-paper white, followed by a smooth display safety knee.
    y = simulate(pipe, x) / ref[1][-1]
    y = np.where(y <= .97, y, 1. - .03**2 / (.03 + np.maximum(y - .97, 0)))
    if not (0 <= y.min() and y.max() <= 1):
        raise ValueError("Unexpected output gamut")
    return y


def gold_profile():
    """Retain upstream metadata and graph inputs for the Gold inspector and classic renderer."""
    stock = "kodak_gold_200"
    raw = (SOURCE / "profiles" / (stock + ".json")).read_bytes()
    src = json.loads(raw)
    data = src["data"]
    assert src["info"]["stock"] == stock
    for key, axis in [("wavelengths", np.linspace(380, 780, 81)), ("log_exposure", np.linspace(-3, 4, 256))]:
        np.testing.assert_allclose(axis, data[key], atol=1e-6)
    reduced = {
        "stock": stock, "name": src["info"]["name"], "author": "Andrea Volpato",
        "project": "https://github.com/andreavolpato/spektrafilm", "commit": REV,
        "path": f"src/spektrafilm/data/profiles/{stock}.json",
        "blob": sha1(f"blob {len(raw)}\0".encode() + raw).hexdigest(),
        "metadata": src["metadata"],
        "modified": "Reduced to layer curves by Codex for Emulsion. Derived data CC BY-SA 4.0. See CHANGELOG.txt.",
        "nm": [380, 780, 81], "logH": [-3, 4, 256],
        "logSensitivity": np.round(data["log_sensitivity"], 6).tolist(),
        "density": np.round(data["density_curves"], 6).tolist(),
    }
    return (json.dumps(reduced, separators=(",", ":"), ensure_ascii=False, allow_nan=False) + "\n").encode()


def main():
    for path, expected in SOURCE_HASHES.items():
        if sha256((SOURCE / path).read_bytes()).hexdigest() != expected:
            raise ValueError("Reference data mismatch for " + path)
    if (SOURCE / "license/SPEKTRAFILM_LICENSE.txt").read_bytes() != (DATA / "SPEKTRAFILM_LICENSE.txt").read_bytes():
        raise ValueError("The upstream license has changed")

    profile = gold_profile()
    ref = reference_gray()
    table = shaper(np.linspace(0, 1, 4097)**2, ref)
    if np.any(np.diff(table) < 0) or table[0] != 0 or abs(table[-1] - 1) > 1e-5:
        raise ValueError("Invalid SDR shaper")
    axis = np.expm1(np.linspace(0, np.log1p(LIMIT*LOG_K), EDGE)) / LOG_K
    grid = np.stack(np.meshgrid(axis, axis, axis, indexing="ij"), -1).reshape(-1, 3)
    levels = (0, 22, 47, 82, 119, 164, 213, 255)
    probes = [(i, i, i) for i in range(256)] + list(product(levels, repeat=3))
    samples = preprocess(linear(np.asarray(probes)/255.), ref)
    exposures = np.vstack([samples * 2.**ev for ev in range(-2, 3)])
    if exposures.max() > LIMIT:
        raise ValueError("Test exposures outside cube domain")

    meta = {"upstream": REV, "paper": PAPER, "edge": EDGE, "logK": LOG_K, "limit": LIMIT,
            "referenceFilms": REFERENCE_FILMS, "share": MODES, "filtersMY": {}, "sha256": {}}
    results = {"sdr.bin": table.astype("<f4").tobytes()}
    fixture = bytearray()
    filters = np.array([neutral_my(n) for n in FILMS])
    reference_my = np.mean([neutral_my(n) for n in REFERENCE_FILMS], axis=0)
    for mode, share in MODES.items():
        for name, balance in zip(FILMS, filters):
            p = config(name)
            my = balance + share * (reference_my - balance)
            p.enlarger.m_filter_neutral, p.enlarger.y_filter_neutral = my
            pipe = SimulationPipeline(p)
            key = name + "_" + mode
            meta["filtersMY"][key] = my.tolist()
            rgb = output(pipe, grid, ref)
            results[key + ".bin"] = np.rint(rgb*65535).astype("<u2").tobytes()
            # No sampling of the baked tables here. These are independent forwards
            # through the external model at all five exposures.
            test = output(pipe, exposures, ref)
            fixture.extend(np.rint(255*test).astype("uint8").tobytes())
            patch = preprocess(linear(np.array([[182., 64., 34.]])/255), ref)
            print(key, my.round(4), "sample", np.rint(255*output(pipe, patch, ref)).astype(int).tolist())
    (DATA / "kodak_gold_200.json").write_bytes(profile)
    for file, contents in results.items():
        meta["sha256"][file] = sha256(contents).hexdigest()
        (DATA / file).write_bytes(contents)
    (ROOT / "tests").mkdir(exist_ok=True)
    (ROOT / "tests/print-oracle.rgb").write_bytes(fixture)
    meta["oracleSHA256"] = sha256(fixture).hexdigest()
    (DATA / "print.json").write_text(json.dumps(meta, indent=2, sort_keys=True) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
