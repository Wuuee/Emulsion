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
