#!/usr/bin/env python3
"""İlk anlaşmadan sonra açılan nöbet sayfasında geri oku. python3 tool/emulator/geri.py eski.apk yeni.apk"""
import sys, time
import dene as d
from dene import P, adb, sh, sonuc, resim, bul, dokun, ekran, kur, ac

for ad, apk in (('eski', sys.argv[1]), ('yeni', sys.argv[2])):
    print('====', ad)
    adb('uninstall', P); kur(apk); ac()
    dokun('Geç', 40); dokun('Dokunarak onayla', 10, kaydir=3); time.sleep(5)
    if bul('^Allow$|^İzin ver$', 3): dokun('^Allow$|^İzin ver$', 3)
    time.sleep(2); resim(f'geri-{ad}')
    print('EKRAN', [t[:60] for t, _ in ekran()][:12])
    acik = bul('Odak modu ve telefon', 8) is not None
    ok = bul('^Geri$|^Back$', 3) is not None
    if ad == 'eski':
        print('SONUC: BİLGİ eski sürüm: sayfa', acik, 'geri oku', ok)
        sh('input keyevent KEYCODE_BACK'); time.sleep(3)
        print('SONUC: BİLGİ eski sürüm, geri hareketinden sonra:', sh('dumpsys activity activities | grep topResumedActivity | head -1').strip()[:140])
        continue
    sonuc('sayfa açıldı', acik); sonuc('geri oku var', ok)
    dokun('^Geri$|^Back$'); time.sleep(2)
    sonuc('ok ana ekrana döndü', bul('^Bugün / Sekme|^Bugün\\b.*Sekme', 6) is not None and bul('Odak modu ve telefon', 2) is None)
    dokun('^Ayarlar'); dokun('Odak modu ve telefon', 5, kaydir=6); time.sleep(2)
    sh('input keyevent KEYCODE_BACK'); time.sleep(2)
    sonuc('geri hareketi Ayarlar\'a döndü', bul('^Ayarlar$', 5) is not None)
    c = sh(f'logcat -d -b crash | grep -c {P}').strip()
    sonuc('çökme yok', c in ('0', ''), c)
print('HATALAR', d.hatalar)
sys.exit(1 if d.hatalar else 0)
