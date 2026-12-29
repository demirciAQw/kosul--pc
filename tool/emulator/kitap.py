#!/usr/bin/env python3
"""MEB kitapları ekranını Android emülatöründe açar (GitHub Actions). Claude'a hiç çıkmaz: anahtar yok.

  python3 tool/emulator/kitap.py yeni.apk
"""
import sys, time
import dene as d
from dene import P, sh, sonuc, resim, bul, dokun, ekran, kur, ac


def main(apk):
    kur(apk)
    ac()
    d.hosgeldin()
    dokun('^Allow$|^İzin ver$', 10)
    time.sleep(2)
    sh(f'am force-stop {P}')
    ac()
    dokun('^Ayarlar')
    sonuc('Koçun dosyaları açılıyor', dokun('^Koçun dosyaları', 10, kaydir=3))
    sonuc('MEB kitapları açılıyor', dokun('^MEB kitapları', 10, kaydir=3))
    time.sleep(2)
    resim('kitaplar')
    print('EKRAN', [t[:160] for t, _ in ekran()][:30])
    sonuc('28 kitap, 7552 sayfa yazıyor', bul('0/28 kitap, 0/7552 sayfa', 5) is not None)
    sonuc('Oku düğmesi tutardan önce yok', bul('^Oku$', 1) is None)
    dokun('^Tutarı hesapla', 5)
    time.sleep(3)
    sonuc('anahtar yokken açıkça söylüyor', bul('API anahtarını gir', 5) is not None)
    resim('kitaplar-anahtarsiz')
    sh('input swipe 540 1700 540 500 300')
    time.sleep(1)
    resim('kitap-listesi')
    print('HATALAR', d.hatalar)
    sys.exit(1 if d.hatalar else 0)


main(sys.argv[1])
