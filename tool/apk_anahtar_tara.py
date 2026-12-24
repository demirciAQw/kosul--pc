"""APK'nın içinde API anahtarı kalmış mı diye bakar.

APK'yı (bir ZIP'tir) baştan sona açar: dex, native kütüphaneler (Dart kodu libapp.so'dadır),
assets, kaynaklar; içteki zip ve gzip dosyaları da açılır. Anahtarı düz (UTF-8) ve UTF-16 yazımla
arar. Bulursa ANAHTARI YAZMAZ, yalnız hangi dosyada olduğunu söyler ve hata koduyla çıkar.
"sk-ant-" önekinin tek başına geçmesi anahtar değildir (uygulama girilen anahtarı onunla denetler).

Kullanım: python3 tool/apk_anahtar_tara.py uygulama.apk
"""
import gzip
import io
import re
import sys
import zipfile

ONEKLER = {'Claude': b'sk-ant-', 'GitHub': b'ghp_', 'GitHub (yeni)': b'github_pat_'}


def _desenler(onek):
    duz = re.escape(onek) + rb'[A-Za-z0-9_-]{16,}'
    genis = b''.join(re.escape(bytes([b])) + rb'\x00' for b in onek) + rb'(?:[A-Za-z0-9_-]\x00){16,}'
    return re.compile(duz), re.compile(genis)


DESENLER = {ad: _desenler(o) for ad, o in ONEKLER.items()}


def tara(ad, veri, sonuc, derinlik=0):
    """[sonuc]: {'dosya': sayi, 'bayt': sayi, 'onek': sayi, 'bulgu': [(dosya, tür)]}"""
    sonuc['dosya'] += 1
    sonuc['bayt'] += len(veri)
    sonuc['onek'] += veri.count(ONEKLER['Claude'])
    for tur, desenler in DESENLER.items():
        if any(d.search(veri) for d in desenler):
            sonuc['bulgu'].append((ad, tur))
    if derinlik >= 4:
        return
    if veri[:4] == b'PK\x03\x04':
        with zipfile.ZipFile(io.BytesIO(veri)) as z:
            for b in z.infolist():
                if not b.is_dir():
                    tara(f'{ad}!{b.filename}', z.read(b), sonuc, derinlik + 1)
    elif veri[:2] == b'\x1f\x8b':
        tara(f'{ad}!gz', gzip.decompress(veri), sonuc, derinlik + 1)


def main(yol):
    with open(yol, 'rb') as f:
        veri = f.read()
    sonuc = {'dosya': 0, 'bayt': 0, 'onek': 0, 'bulgu': []}
    tara('apk', veri, sonuc)
    if not any(s in veri for s in (b'classes.dex',)) or b'libapp.so' not in veri:
        print('HATA: dex ya da libapp.so görünmüyor, bu beklenen APK değil.')
        return 2
    print(f"Taranan: {sonuc['dosya']} dosya, {sonuc['bayt']} bayt. Yalnız önek geçişi: {sonuc['onek']}.")
    if sonuc['bulgu']:
        for ad, tur in sonuc['bulgu']:
            print(f'ANAHTAR BULUNDU ({tur}): {ad} (değeri yazılmadı)')
        return 1
    print('Anahtar bulunmadı.')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1]))
