"""Tarayıcının kendisi çalışıyor mu: uydurma anahtar koyulan sahte APK'larda bulmalı, temizinde bulmamalı.
Uydurma anahtar parçalardan kurulur; depoda anahtara benzeyen bir metin durmaz."""
import contextlib
import gzip
import io
import os
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import apk_anahtar_tara as t  # noqa: E402

UYDURMA = 'sk-' + 'ant-' + 'api03-' + 'UYDURMA' * 8


def calistir(**ek):
    b = io.BytesIO()
    with zipfile.ZipFile(b, 'w', zipfile.ZIP_DEFLATED) as z:
        z.writestr('classes.dex', b'dex')
        z.writestr('lib/arm64-v8a/libapp.so', b'\x7fELF sk-ant-\xe2\x80\xa6 sk-ant- \x00')
        for ad, veri in ek.items():
            z.writestr(ad, veri)
    with tempfile.NamedTemporaryFile(suffix='.apk') as f:
        f.write(b.getvalue())
        f.flush()
        c = io.StringIO()
        with contextlib.redirect_stdout(c):
            kod = t.main(f.name)
    return kod, c.getvalue()


class Tarama(unittest.TestCase):
    def test_temiz_apk_ve_yalniz_onek(self):
        kod, cikti = calistir()
        self.assertEqual(kod, 0, cikti)

    def test_her_bicimde_bulur_ve_yazmaz(self):
        ic = io.BytesIO()
        with zipfile.ZipFile(ic, 'w', zipfile.ZIP_DEFLATED) as z:
            z.writestr('a.txt', UYDURMA)
        for ad, veri in {'duz': UYDURMA.encode(), 'utf16': UYDURMA.encode('utf-16-le'), 'gz': gzip.compress(UYDURMA.encode()), 'zip': ic.getvalue()}.items():
            with self.subTest(ad):
                kod, cikti = calistir(**{ad: b'x' + veri if ad in ('duz', 'utf16') else veri})
                self.assertEqual(kod, 1, cikti)
                self.assertNotIn('UYDURMA', cikti)


if __name__ == '__main__':
    unittest.main()
