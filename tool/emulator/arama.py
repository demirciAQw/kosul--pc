#!/usr/bin/env python3
"""Koçun web araması: Android emülatöründe, sahte Claude ile. python3 tool/emulator/arama.py yeni.apk"""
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
yaz('basvuru%sne%szaman')
dokun('^Gönder', 8); time.sleep(12)
sh('input keyevent KEYCODE_BACK'); time.sleep(1)
resim('cevap')
print('EKRAN', ' ~ '.join(t[:120] for t, _ in ekran()))
l = istekler()
web = [x for x in l if 'web_search_2025' in json.dumps(x.get('tools', []))]
sonuc('üç istek: koç, arama, koç', len([x for x in l if 'Bir sohbetin' not in json.dumps(x, ensure_ascii=False)]) == 3, len(l))
sonuc('arama isteği yalnız soru ve gün', len(web) == 1 and len(web[0]['messages']) == 1 and web[0]['messages'][0]['content'].startswith('Bugün: ') and 'basvuru ne zaman' not in json.dumps(web[0]))
sonuc('cevap ve kaynak görünür', bul('Onaylarsan ekliyorum', 5) is not None and bul('osym.gov.tr', 5) is not None)
sonuc('onay kartı ne yazılacağını gösterir', bul('Görev: YKS basvurusu', 5) is not None)
sonuc('onaydan önce yazılmadı', sql("SELECT (SELECT COUNT(*) FROM yapilacaklar WHERE baslik LIKE 'YKS%')||(SELECT COUNT(*) FROM alarmlar WHERE metin='Basvur')") == '00')
sh(f'am force-stop {P}'); time.sleep(1); ac(); dokun('^Koç / Sekme'); time.sleep(3)
sonuc('uygulama kapanınca kart durur', bul('Bunları kaydetsin mi', 6) is not None)
dokun('^Evet$'); time.sleep(3)
sonuc('Evet sonrası görev ve açık alarm', sql("SELECT (SELECT COUNT(*) FROM yapilacaklar WHERE baslik LIKE 'YKS%')||(SELECT durum FROM alarmlar WHERE metin='Basvur')") == '1acik', sql("SELECT metin,durum FROM alarmlar"))
resim('onaydan-sonra')
dokun('^osym.gov.tr', 5); time.sleep(1); resim('baglanti')
sonuc('Aç düğmesi', dokun('^Aç$', 5)); time.sleep(4)
ust = sh('dumpsys activity activities | grep -E "topResumedActivity|mResumedActivity" | head -2')
sonuc('tarayıcı açıldı', P not in ust and 'launcher' not in ust.lower() and ust.strip() != '', ust.strip()[:160])
ac(); dokun('^Ayarlar'); time.sleep(2)
sonuc('ayar görünür', bul("Web'de arama", 5, kaydir=14) is not None)
time.sleep(1); resim('ayar')
c = sh(f'logcat -d -b crash | grep -c {P}').strip()
sonuc('çökme yok', c in ('0', ''), c)
print('HATALAR', d.hatalar)
sys.exit(1 if d.hatalar else 0)
