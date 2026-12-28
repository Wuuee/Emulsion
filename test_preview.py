import io
import unittest
import numpy as np
from PIL import Image, ImageCms
from preview import render, sample, load_photo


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


if __name__ == '__main__':
    unittest.main()
