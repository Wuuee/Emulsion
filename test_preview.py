import io
import unittest
import numpy as np
from PIL import Image, ImageCms
from preview import render, sample, load_photo
from reference import DATA, FILMS, model, profile
from verify_swift import FILMS as ORACLE_FILMS, PATCHES, verify
import hashlib
import json


class TestPreview(unittest.TestCase):
    def test_import(self):
        photo = Image.new('RGB',(1200,800),(150,90,30))
        meta = Image.Exif()
        meta[274] = 6
        icc = ImageCms.ImageCmsProfile(ImageCms.createProfile('sRGB')).tobytes()
        buf = io.BytesIO()
        photo.save(buf,'JPEG',icc_profile=icc,exif=meta)
        buf.seek(0)
        self.assertEqual(load_photo(buf).size,(288,432))

    def test_patch(self):
        im = sample()
        self.assertEqual(render(im,0,0).getpixel((100,100)), (169,95,48))
        self.assertNotEqual(render(im,-50,0).getpixel((100,100)), (169,95,48))
        self.assertEqual(im.getpixel((100,100)),(182,64,34))

    def test_simulator_fixtures(self):
        for shift, ev, expected in [(0,0,(169,95,48)),(-50,0,(132,95,48)),(50,1,(235,133,62))]:
            with self.subTest(shift=shift, ev=ev):
                self.assertEqual(render(sample(),shift,ev).getpixel((30,160)),expected)

    def test_three_layers(self):
        im = sample()
        self.assertEqual(render(im,-20,.3,25,45).getpixel((30,160)), (173,134,69))
        ref = np.asarray(render(im,0,0))
        for i, offsets in enumerate([(25,0,0), (0,25,0), (0,0,45)]):
            r,g,b = offsets
            changed = np.asarray(render(im,r,0,g,b))
            self.assertEqual(np.any(ref != changed, axis=(0,1)).tolist(), [c == i for c in range(3)])
            np.testing.assert_allclose(changed[-1], ref[-1], atol=1)

    def test_gray(self):
        gray = Image.fromarray(np.arange(256,dtype='uint8')[None,:]).convert('RGB')
        for ev in [-2,0,2]:
            a = np.array(render(gray,0,ev),int)
            self.assertTrue((np.diff(a,axis=1)>=0).all())
            for shift in [-50,50]:
                self.assertTrue((np.abs(a-np.array(render(gray,shift,ev)))<=1).all())
            self.assertTrue((np.ptp(a,axis=2)<=1).all())


class TestFilmStocks(unittest.TestCase):
    def test_resource_integrity(self):
        digests = {
            "SPEKTRAFILM_LICENSE.txt": "76d629501783ae52e8d63aee1e054c1e1a9713b9fe7d36fb306e25b1d14b24e9",
            "kodak_portra_400.json": "46a220413732d06e6303fa9875f9dcae4463963450467b278c818187830e07db",
            "kodak_ektar_100.json": "a4b31000f8c7ce218a022f4e11f9da15bf4ed3727e15ae0fd7f68ddbfc5bbcfd",
            "fujifilm_pro_400h.json": "98b4a52b16f474df70349f6c45015136638e4468988c181803a4a7a6a2b913d3",
            "kodak_gold_200.json": "95087507d37e95cfc98a23c76bfa074bd6930c3d728c1e09175214db4bb05e6f",
            "ilford_hp5_plus_400.json": "6a01776c6b1514d3e77563b49f41f2c04ecf5b2b6ae9b5147d30ca97e94f58eb",
        }
        for filename, digest in digests.items():
            self.assertEqual(hashlib.sha256((DATA / filename).read_bytes()).hexdigest(), digest)
        self.assertIn("Andrea Volpato", (DATA / "CHANGELOG.txt").read_text(encoding="utf-8"))
        for name in FILMS:
            p = json.loads((DATA / (name + ".json")).read_text(encoding="utf-8"))
            if "logSensitivity" in p:
                self.assertIn("CC BY-SA 4.0", p["metadata"]["license"])
            sens, density = profile(name)
            self.assertEqual(sens.shape, (81, 3))
            self.assertTrue((np.diff(density, axis=0) >= 0).all())

    def test_hp5_characteristic_and_wedge_fit(self):
        # Separate readings from the ILFORD Nov 2018 chart (p. 5), excluded
        # from fitting. These check transcription, not accuracy vs a real scan.
        readings = np.array([
            (.380,.177), (.873,.229), (1.146,.295), (1.418,.420), (1.743,.610),
            (2.029,.814), (2.327,1.004), (2.678,1.228), (2.924,1.385),
            (3.301,1.629), (3.574,1.806), (3.911,2.010), (4.106,2.135)])
        sens, density = profile("ilford_hp5_plus_400")
        relative = np.linspace(-1,6,len(density))
        estimated = np.interp(readings[:,0], relative, density[:,0])
        error = abs(estimated - readings[:,1])
        self.assertLess(error.max(), .020)
        self.assertLess(error.mean(), .010)
        self.assertTrue((sens[np.arange(380,781,5) >= 660] == 0).all())
        np.testing.assert_allclose(sens[[4,14,24,34,44,54],0],
                                   [.68,.82,.78,.94,.91,.15], atol=.04)

    def test_model_identity(self):
        patches = Image.new("RGB", (1,1), (182,64,34))
        expected = [(172,81,36), (185,79,36), (169,83,34), (173,79,34), (109,109,109)]
        for name, pixel in zip(FILMS, expected):
            self.assertEqual(render(patches,35,0,20,15,stock=name,mode=None).getpixel((0,0)), pixel)
            b,w,_ = model(name)
            np.testing.assert_allclose((b.T@w).sum(0),1,atol=1e-12)
        self.assertEqual(len(set(expected)), len(FILMS))

    def test_hue_neutrality_and_highlights(self):
        levels = Image.fromarray(np.arange(256,dtype="uint8")[None,:]).convert("RGB")
        for stock in FILMS:
            image = np.asarray(render(levels,0,0,stock=stock,mode=None),int)[0]
            self.assertTrue((np.diff(image,axis=0)>=0).all())
            self.assertLessEqual(np.ptp(image[118]),1)
            self.assertLessEqual(np.max(np.abs(image[118]-118)),1)
            self.assertGreaterEqual(len(np.unique(image[224:],axis=0)), 10)
            self.assertLess(np.max(image),255)
        mono = np.asarray(render(sample(),0,0,stock="ilford_hp5_plus_400"))
        self.assertEqual(np.ptp(mono,axis=-1).max(),0)

    def test_direct_integration(self):
        self.assertEqual(tuple(FILMS), ORACLE_FILMS)
        chart = Image.fromarray(np.array([PATCHES],dtype="uint8"))
        out = b"".join(render(chart,0,ev,stock=stock,mode=None).tobytes()
                       for stock in FILMS for ev in range(-2,3))
        verify(out, "NumPy")
        with self.assertRaises(ValueError):
            verify(out[:-1])


if __name__ == '__main__':
    unittest.main()
