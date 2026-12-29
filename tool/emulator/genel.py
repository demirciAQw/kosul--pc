#!/usr/bin/env python3
"""Genel sohbet ve harcama sınırı: Android emülatöründe, sahte Claude ile. python3 tool/emulator/genel.py yeni.apk"""
import atexit, json, os, subprocess, sys, time
import dene as d
from dene import P, adb, sh, sonuc, resim, bul, dokun, ekran, kur, ac
import re

DB = f'/data/data/{P}/app_flutter/kocum.sqlite'
sql = lambda q: sh(f'sqlite3 {DB} "{q}"').strip()


def yaz(metin):
    sh('rm -f /sdcard/u.xml; uiautomator dump /sdcard/u.xml')
    a, b, c, e = [tuple(map(int, m)) for m in re.findall(r'class="android.widget.EditText"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', sh('cat /sdcard/u.xml'))][-1]
    sh(f'input tap {(a + c) // 2} {(b + e) // 2}')
    time.sleep(1.5)
    sh(f'input text "{metin}"')
    time.sleep(1)


def istekler():
    return [json.loads(x)['govde'] for x in open('/tmp/sahte_api.log')] if os.path.exists('/tmp/sahte_api.log') else []


adb('root'); time.sleep(3); adb('wait-for-device')
sh('settings put global auto_time_zone 0; setprop persist.sys.timezone Europe/Istanbul')
s = subprocess.Popen([sys.executable, 'tool/emulator/sahte_api.py', 'sunucu'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
atexit.register(s.kill)
kur(sys.argv[1]); ac(); d.hosgeldin(); dokun('^Allow$|^İzin ver$', 10)
dokun('^Koç / Sekme'); time.sleep(3)
if bul('^Anladım$|^Tamam$', 3): dokun('^Anladım$|^Tamam$', 3)
resim('ana')
sonuc('yeni sohbet', dokun('^Yeni sohbet$', 8)); time.sleep(2)
resim('yeni')
sonuc('Genel seçilir', dokun('^Genel($| /)', 8)); time.sleep(2)
resim('genel-bos')
yaz('roma%starihini%sseviyorum')
dokun('^Gönder', 8); time.sleep(9)
sh('input keyevent KEYCODE_BACK'); time.sleep(1)
resim('genel-cevap')
l = [x for x in istekler() if 'general-purpose' in json.dumps(x.get('system', ''))]
sonuc('tek hafif istek', len(l) == 1 and len(json.dumps(l[0])) < 9000 and [t['name'] for t in l[0]['tools']] == ['dosya_ac', 'web_ara'], [len(json.dumps(x)) for x in l])
sonuc('cevap görünür', bul('Imparatorluk', 5) is not None)
sonuc('yalnız bilgi yazıldı', sql("SELECT (SELECT COUNT(*) FROM koc_bilgiler WHERE deger='Roma tarihini seviyor')||(SELECT COUNT(*) FROM yapilacaklar WHERE baslik='YASAK')") == '10')
sonuc('kanal genel', sql("SELECT proje_id FROM koc_kanallar") == 'genel')
yaz('pahali%ssoru')
dokun('^Gönder', 8); time.sleep(7)
sh('input keyevent KEYCODE_BACK'); time.sleep(1)
resim('sinira-yakin')
sonuc('sınıra yaklaşınca uyarı', bul('Bugünkü sınırın %', 5) is not None)
yaz('pahali%ssoru%siki')
dokun('^Gönder', 8); time.sleep(7)
sh('input keyevent KEYCODE_BACK'); time.sleep(1)
sonuc('doldu uyarısı', bul('Bugünkü sınır doldu', 5) is not None)
n = len(istekler())
yaz('bir%ssoru%sdaha')
dokun('^Gönder', 8); time.sleep(4)
sh('input keyevent KEYCODE_BACK'); time.sleep(1)
sonuc('dolunca istek gitmez', len(istekler()) == n and bul('Bugünlük yeter', 5) is not None, (n, len(istekler())))
resim('doldu')
sonuc('Değiştir ayarları açar', dokun('^Değiştir$', 5)); time.sleep(3)
sonuc('sınır ayarı görünür', bul('Günlük harcama sınırı', 5, kaydir=14) is not None)
time.sleep(1); resim('ayar')
b = bul('0,50', 5); print('ACILIR', b, flush=True); sh(f'input tap 990 {b[1][1]}'); time.sleep(2); resim('ayar-secim')
sonuc('sınır değişir', dokun('^1,00', 5)); time.sleep(1)
sonuc('ayar yazıldı', '"gunluk_sent":100' in sql("SELECT meta_value FROM app_meta WHERE meta_key='koc.ayarlar'"), sql("SELECT meta_value FROM app_meta WHERE meta_key IN ('koc.ayarlar','koc.maliyet')"))
sh(f'am force-stop {P}'); time.sleep(1); ac(); dokun('^Koç / Sekme'); time.sleep(3)
print('EKRAN', ' ~ '.join(t[:80] for t, _ in ekran()))
dokun('Sohbet listesini açar|Ana kanal', 5); time.sleep(2); resim('liste')
sonuc('listede Genel sohbet', bul('Genel sohbet', 5) is not None)
c = sh(f'logcat -d -b crash | grep -c {P}').strip()
sonuc('çökme yok', c in ('0', ''), c)
print('HATALAR', d.hatalar)
sys.exit(1 if d.hatalar else 0)
