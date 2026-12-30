"""Only shipped tables, synthetic probes and a direct external fixture. No network."""
from itertools import product
import json
import unittest

import numpy as np
from PIL import Image

from preview import render
from print_engine import COLORS, DATA, EDGE, MODES, prepare, print_rgb, interpolate, table
from verify_swift import PATCHES, verify_print


class TestPrint(unittest.TestCase):
    def test_external_fixture(self):
        grid = Image.fromarray(np.array([PATCHES], dtype=np.uint8))
        raw = b"".join(render(grid, 50, ev, 30, 40, stock, mode).tobytes()
                       for mode, stock, ev in product(MODES, COLORS, range(-2, 3)))
        verify_print(raw, "NumPy")
        with self.assertRaises(ValueError):
            verify_print(raw[:-1])
        with self.assertRaises(ValueError):
            verify_print(bytes(len(raw)))

    def test_optical_recipe(self):
        meta = json.loads((DATA/"print.json").read_text())
        filters = meta["filtersMY"]
        neutral = np.array([filters[n+"_neutral"] for n in COLORS])
        proof = np.array([filters[n+"_proof"] for n in COLORS])
        self.assertEqual(meta["referenceFilms"], list(COLORS[:3]))
        np.testing.assert_allclose(proof, .75*neutral + .25*neutral[:3].mean(axis=0), atol=1.e-8)
        self.assertLess(np.max(np.abs(proof-neutral)), 5.4)
        self.assertEqual(len(set(meta["sha256"].values())), 2*len(COLORS)+1)

    def test_compatibility_and_gold(self):
        # Keep pre-1.4 project settings stable even if more stocks are added.
        import hashlib
        legacy = {
            "fujifilm_pro_400h_neutral.bin": "5b1d8e85b6abf737b4d9fa08981968e96936d4644847f5901572cf042f34eecf",
            "fujifilm_pro_400h_proof.bin": "b211e6f5da7ea050af7a27c22cc6f933c8cc580acf49c00050be7a8307d847ea",
            "kodak_ektar_100_neutral.bin": "d214b5007680a09f728f7520a174a5440d77bc56e059e71ec228d7edcdb4ae93",
            "kodak_ektar_100_proof.bin": "e0121a91ca2ff428663eb40dff3fe8bbd257fda078921394115fb3ce2d5ae6f9",
            "kodak_portra_400_neutral.bin": "25f1e1371656d6e91491b0528b4d28a41ce372d22c4f854c748d9d1fba4925b1",
            "kodak_portra_400_proof.bin": "e4d08918108ad4d40e1f61ce0620ec6108a0fd3f516a0c8ca528ccb92c332b71",
            "sdr.bin": "19c8a51f85bd6a0d28ca5b99091099a13eafb6f81cb5a65f48c40549e6d5da1d"
        }
        for file, digest in legacy.items():
            self.assertEqual(hashlib.sha256((DATA/file).read_bytes()).hexdigest(), digest)
        original = (DATA.parent.parent/"tests/print-oracle.rgb").read_bytes()
        stride = 5*len(PATCHES)*3
        previous = b"".join(original[i*stride:(i+3)*stride] for i in (0, 4))
        self.assertEqual(hashlib.sha256(previous).hexdigest(),
                         "5f2d1d8700e86714aca44e420f1dd2c0e5b58a5ae63305bf0c9818f1b7663bbf")
        gold = json.loads((DATA/"kodak_gold_200.json").read_text(encoding="utf8"))
        self.assertEqual(gold["blob"], "c4ee86767ca1ac69300537e443d9cacd4fd50e78")
        patch = np.array([[182,64,34]], np.uint8)
        self.assertEqual(print_rgb(patch, "kodak_gold_200", "neutral").tolist(), [[186,51,27]])

    def test_cube_axes_and_bounds(self):
        rgb = np.array(list(product([0., .002, .04, .169, .57, 1., 3., 16.], repeat=3)))
        axis = np.linspace(0, 1, EDGE)
        cube = np.stack(np.meshgrid(axis, axis, axis, indexing="ij"), -1).reshape(-1, 3)
        np.testing.assert_allclose(interpolate(cube, rgb), np.log1p(rgb*64)/np.log(1025), atol=1.e-12)
        np.testing.assert_allclose(interpolate(cube, np.array([[-4, 0, 18]])), [[0, 0, 1]])
        for stock in COLORS:
            c = table(stock + "_proof.bin")
            self.assertFalse(c.flags.writeable)

    def test_tone_and_near_black(self):
        x = np.arange(256, dtype=np.uint8)
        g = np.repeat(x[:, None], 3, axis=1)
        scene = prepare(g)
        self.assertTrue(np.all(np.diff(scene[:, 0]) >= 0))
        np.testing.assert_allclose(scene[[0, -1]], [[0,0,0], [1,1,1]], atol=1.e-6)
        for stock in COLORS:
            for mode in MODES:
                y = print_rgb(g, stock, mode).astype(int)
                self.assertLessEqual(np.ptp(y[118]), 21 if mode == 'proof' else 2)
                self.assertGreaterEqual(np.min(y[255]), 235)
                dark = print_rgb(np.array([[0,0,0], [0,0,1], [1,0,0]], np.uint8), stock, mode).astype(int)
                self.assertLessEqual(abs(dark[0]-dark[1:]).max(), 2)

    def test_legacy_and_ignored_controls(self):
        patch = Image.new("RGB", (1,1), (182,64,34))
        for name, expected in zip(COLORS, [(181,51,26), (183,46,25), (172,55,26), (188,52,27)]):
            self.assertEqual(render(patch, 0, 0, stock=name).getpixel((0,0)), expected)
            self.assertEqual(render(patch, 50, 0, 20, -30, name, "proof").getpixel((0,0)), expected)
            self.assertNotEqual(render(patch, 0, 0, stock=name, mode=None).getpixel((0,0)), expected)
        for name in ("ilford_hp5_plus_400", "studio"):
            self.assertEqual(render(patch, 0, 0, stock=name, mode=None).tobytes(),
                             render(patch, 0, 0, stock=name, mode="proof").tobytes())
        with self.assertRaises(ValueError):
            print_rgb(np.asarray(patch), COLORS[0], "unknown")
