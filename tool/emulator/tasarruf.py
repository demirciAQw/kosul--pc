#!/usr/bin/env python3
"""Koçun harcaması: Android emülatöründe, sahte Claude ile. python3 tool/emulator/tasarruf.py yeni.apk"""
import atexit, json, os, re, subprocess, sys, time
import dene as d
from dene import P, adb, sh, sonuc, resim, bul, dokun, ekran, kur, ac

DB = f'/data/data/{P}/app_flutter/kocum.sqlite'
sql = lambda q: sh(f'sqlite3 {DB} "{q}"').strip()


def yaz(metin, bekle=5):
    sh('rm -f /sdcard/u.xml; uiautomator dump /sdcard/u.xml')
    a, b, c, e = [tuple(map(int, m)) for m in re.findall(r'class="android.widget.EditText"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', sh('cat /sdcard/u.xml'))][-1]
    sh(f'input tap {(a + c) // 2} {(b + e) // 2}'); time.sleep(1.5)
    sh(f'input text "{metin.replace(" ", "%s")}"'); time.sleep(1)
    dokun('^Gönder', 8); time.sleep(bekle)
    sh('input keyevent KEYCODE_BACK'); time.sleep(1)


def istekler():
    return [json.loads(x)['govde'] for x in open('/tmp/sahte_api.log')] if os.path.exists('/tmp/sahte_api.log') else []


def baglam(j):
    return '\n'.join(m['content'] if isinstance(m['content'], str) else json.dumps(m['content'], ensure_ascii=False) for m in j['messages'] if m['role'] == 'system')


adb('root'); time.sleep(3); adb('wait-for-device')
sh('settings put global auto_time_zone 0; setprop persist.sys.timezone Europe/Istanbul')
s = subprocess.Popen([sys.executable, 'tool/emulator/sahte_api.py', 'sunucu'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
atexit.register(s.kill)
kur(sys.argv[1]); ac(); d.hosgeldin(); dokun('^Allow$|^İzin ver$', 10)
dokun('^Koç / Sekme'); time.sleep(3)
if bul('^Anladım$|^Tamam$', 3): dokun('^Anladım$|^Tamam$', 3)

# Telefonun kendi cevapları: Claude'a istek gitmez.
yaz('yarin 21 30 a alarm kur')
sonuc('alarmı telefon kurdu', bul('Kurdum: yarın 21:30', 5) is not None)
yaz('odevlerim neler')
sonuc('ödevi telefon söyledi', bul('Açık ödevin ya da görevin yok', 5) is not None)
yaz('23 30 da yattim 7 45 te kalktim')
sonuc('uykuyu telefon yazdı', bul('8 saat 15 dakika uyumuşsun', 5) is not None)
sonuc('istek gitmedi', len(istekler()) == 0, len(istekler()))
sonuc('kayıtlar yazıldı', sql("SELECT (SELECT COUNT(*) FROM alarmlar WHERE metin='Alarm')") == '1', sql("SELECT id, metin FROM alarmlar"))
resim('telefon')

# Koça giden: kısa mesajda rehber yok, plan isteyince var.
yaz('biraz sikildim ya', 7)
l = istekler()
print('BAGLAM', baglam(l[0])[:1500].replace('\n', ' ~ '), [t.get('name') for t in l[0].get('tools', [])], flush=True)
sonuc('kısa istek', len(l) == 1 and not re.search('# Rehber: (?!takvim)', baglam(l[0])) and [t['name'] for t in l[0]['tools']] == ['oku'], [len(json.dumps(x, ensure_ascii=False)) for x in l])
yaz('yarin icin plan yapalim', 9)
l = istekler()
sonuc('planda rehber gider', '# Rehber: plan' in baglam(l[1]) and l[0]['system'] == l[1]['system'], len(l))
son = json.dumps(l[-1]['messages'][-1], ensure_ascii=False)
sonuc('koç eksik raporu aldı', len(l) == 3 and 'tool_result' in son, son[:300])
sonuc('cevap görünür', bul('Plan hazir', 5) is not None)
resim('koc')

# Ayarlar: döküm ve anahtarlar.
sonuc('ayarlar', dokun('^Ayarlar', 8)); time.sleep(3)
sonuc('basit işler anahtarı', bul('Basit işleri telefon yapsın', 5, kaydir=14) is not None)
resim('ayar')
sonuc('hazır tut anahtarı', bul('Aralarda hazır tut', 5, kaydir=4) is not None)
print('EKRAN', ' ~ '.join(t[:120] for t, _ in ekran()))
sonuc('döküm', bul('Nereye gitti', 5, kaydir=8) is not None)
[(sh('input swipe 540 1900 540 900 400'), time.sleep(1), resim(f'dokum{i}')) for i in range(3)]
print('EKRAN', ' ~ '.join(t[:120] for t, _ in ekran()))
print('MALIYET', sql("SELECT meta_key, meta_value FROM app_meta WHERE meta_key LIKE 'koc.maliyet%'"))
c = sh(f'logcat -d -b crash | grep -c {P}').strip()
sonuc('çökme yok', c in ('0', ''), c)
print('HATALAR', d.hatalar)
sys.exit(1 if d.hatalar else 0)
