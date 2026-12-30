#!/usr/bin/env python3
"""Çıkış soruları ve ses: Android emülatöründe. python3 tool/emulator/ses.py yeni.apk cikis|ses"""
import atexit, json, os, re, subprocess, sys, time
import dene as d
from dene import P, adb, sh, sonuc, resim, bul, dokun, ekran, kur, ac, bildirimler

DB = f'/data/data/{P}/app_flutter/kocum.sqlite'
sql = lambda q: sh(f'sqlite3 {DB} "{q}"').strip()


def tarih(saat, dk, sn=0, gun=28):  # 2026-12-28 pazartesi
    for _ in range(5):
        sh('settings put global auto_time 0'); sh(f'date 12{gun:02}{saat:02}{dk:02}2026.{sn:02}'); time.sleep(1)
        if sh('date +%m%d%H%M').strip() == f'12{gun:02}{saat:02}{dk:02}': return
    print('SAAT AYARLANAMADI', sh('date'))


def bekle(f, sn):
    t0 = time.time()
    while time.time() - t0 < sn:
        r = f()
        if r:
            return r
        time.sleep(1)


def koc_bildirimi():
    """Ekrandaki koç bildirimlerinin metni."""
    _, x = bildirimler()
    return [m for m in re.findall(r'NotificationRecord\([^)]*pkg=' + re.escape(P) + r'[^\n]*id=5[23]\d\d.*?android\.text=\S* \((.*?)\)\n', x, re.S)]


def soru(parca):
    return [m for m in koc_bildirimi() if parca in m]


def ekle(bolum, bas):
    if not dokun(f'^{bolum} saatini ekle', 8):
        return False
    time.sleep(1)
    var = bul(f'Başlangıç.*{bas}', 5) is not None
    if not var: print('KALEM', [t[:60] for t, _ in ekran()]); resim('kalem-' + bolum)
    dokun('^Kaydet$'); time.sleep(2)
    return var


def evde():
    sh('input keyevent KEYCODE_HOME'); time.sleep(4)


adb('root'); time.sleep(3); adb('wait-for-device')
sh('settings put global hide_error_dialogs 1; settings put global auto_time 0; settings put global auto_time_zone 0; settings put system screen_off_timeout 600000; cmd alarm set-timezone Europe/Istanbul; setprop persist.sys.timezone Europe/Istanbul')
tarih(7, 30)
s = subprocess.Popen([sys.executable, 'tool/emulator/sahte_api.py', 'sunucu'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
atexit.register(s.kill)
kur(sys.argv[1]); ac(); d.hosgeldin(); dokun('^Allow$|^İzin ver$', 10)


def cikis():
    resim('ilk')
    sonuc('eksik saat kartı ve okul', ekle('Okul', '08:00'))
    sonuc('DYK', ekle('DYK', '16:00'))
    sonuc('etüt', ekle('Etüt', '19:00'))
    resim('saatler')
    print('TAKVİM', sql('SELECT tur, baslik, baslangic_dk, bitis_dk, gunler FROM takvim_kalemleri'))
    sonuc('kart kalktı', bul('Saatlerini bilmiyorum', 2) is None)
    sonuc('mikrofon izni henüz istenmedi', 'RECORD_AUDIO: granted=true' not in sh(f'dumpsys package {P}'))
    evde()
    print('PLAN', sql("SELECT datetime(zaman,'unixepoch','localtime'), sablon, metin FROM koc_bildirimler WHERE durum='planli' ORDER BY zaman LIMIT 8"))
    tarih(7, 41); time.sleep(20)
    sonuc('uyku sorusu okuldan önce', bool(soru('uykun')), koc_bildirimi())
    sh('service call notification 1 > /dev/null'); time.sleep(2)
    # Okul içinde, DYK başında ve sonunda susar.
    for sa, dk in [(9, 59), (12, 14), (15, 59), (16, 29), (17, 28)]:
        tarih(sa, dk, 50); time.sleep(25)
        sonuc(f'{sa}:{dk + 1} sessiz', not koc_bildirimi(), koc_bildirimi())
    tarih(17, 32, 50)
    m = bekle(lambda: soru('nasıl geçti'), 150)
    sonuc('DYK çıkışında soru geldi', bool(m) and 'nasıl geçti' in m[0], f'{m} {sh("date +%H:%M:%S").strip()}')
    sh('cmd statusbar expand-notifications'); time.sleep(2); resim('cikis-bildirimi')
    dokun('Günün nasıl geçti', 8); time.sleep(6)
    sonuc('dokununca form açıldı', bul('Sesle anlat', 10) is not None)
    resim('cikis-formu')
    print('EKRAN', ' ~ '.join(t[:80] for t, _ in ekran()))
    dokun('^Günün nasıl geçti\\?$|^DYK nasıl geçti\\?$', 5)
    sh('input text yorucuydu'); time.sleep(1); sh('input keyevent KEYCODE_BACK'); time.sleep(1)
    dokun('^Kaydet$'); time.sleep(4)
    print('GÜNLÜK', sql('SELECT gun, tur, metin, kaynak FROM koc_gunluk'), sql("SELECT anahtar, durum FROM koc_takipler"))
    sonuc('gün notu yazıldı', 'yorucuydu' in sql('SELECT metin FROM koc_gunluk'))
    evde(); sh('service call notification 1 > /dev/null')
    tarih(19, 58); time.sleep(25)
    sonuc('etütte sessiz', not koc_bildirimi(), koc_bildirimi())
    tarih(21, 2, 30)
    m = bekle(lambda: soru('bitti'), 200)
    sonuc('etüt çıkışında soru geldi', bool(m) and 'bitti' in m[0], f'{m} {sh("date +%H:%M:%S").strip()}')
    # Bildirime dokunmadan uygulama açılınca pencere kendiliğinden gelir.
    ac()
    sonuc('uygulama açılınca etüt penceresi kendiliğinden', bul('^Bitirdim$', 12) is not None)
    resim('etut-formu')
    dokun('^Bitirdim$'); dokun('^Kaydet$'); time.sleep(5)
    sonuc('ardından yanlışlar', bul('Fotoğraf çek', 8) is not None)
    resim('yanlis')
    dokun('^Çıkmadı$'); time.sleep(3)
    sonuc('kapandı', bul('Fotoğraf çek', 2) is None)
    sonuc('hiç istek gitmedi', not os.path.exists('/tmp/sahte_api.log'))


def form():
    sonuc('okul', ekle('Okul', '08:00'))
    evde(); sh('service call notification 1 > /dev/null')
    tarih(15, 58); m = bekle(lambda: soru('nasıl geçti'), 420)
    sonuc('okul çıkışında soru geldi', bool(m), f'{m} {sh("date +%H:%M:%S").strip()}')
    sh('cmd statusbar expand-notifications'); time.sleep(2)
    dokun('Günün nasıl geçti', 8); time.sleep(6)
    alan = lambda: [tuple(map(int, m)) for m in re.findall(r'class="android.widget.EditText"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', (sh('rm -f /sdcard/u.xml; uiautomator dump /sdcard/u.xml'), sh('cat /sdcard/u.xml'))[1])]
    print('ALAN', alan())
    for n, soz in enumerate(['yorucuydu', 'Fizik', 'Optik']):
        a, b, c, e = alan()[n]
        sh(f'input tap {(a + c) // 2} {(b + e) // 2}'); time.sleep(1.5)
        sh(f'input text {soz}'); time.sleep(1.5); resim('form-' + soz)
        if 'mInputShown=true' in sh('dumpsys input_method'): sh('input keyevent KEYCODE_BACK'); time.sleep(1.5)
    resim('form-dolu'); dokun('^Kaydet$'); time.sleep(4); resim('form-sonra')
    print('GÜNLÜK', sql('SELECT gun, ders, konu, tur, metin, kaynak FROM koc_gunluk'), sql('SELECT anahtar, durum FROM koc_takipler'))
    g = sql('SELECT ders, konu, metin FROM koc_gunluk')
    sonuc('gün notu yazıldı', 'yorucuydu' in g)
    sonuc('ders ve konu yazıldı', 'Optik' in sql('SELECT ders, konu FROM okulda_islenen'), sql('SELECT ders, konu, kaynak FROM okulda_islenen'))
    sonuc('soru kapandı', 'cevaplandi' in sql("SELECT durum FROM koc_takipler WHERE anahtar LIKE 'okul:%'") or not soru('nasıl geçti'), sql('SELECT anahtar, durum FROM koc_takipler'))
    sonuc('hiç istek gitmedi', not os.path.exists('/tmp/sahte_api.log'))


def mikrofon():
    """Mikrofonu şu an kullanan bizim ya da tanıma hizmeti mi."""
    return re.findall(r'RECORD_AUDIO.*?(?:Running start|running)', sh('dumpsys appops --op RECORD_AUDIO'), re.S)


def ses():
    print('TANIMA', sh('cmd package query-services --brief -a android.speech.RecognitionService'))
    print('OKUMA', sh('cmd package query-services --brief -a android.intent.action.TTS_SERVICE'))
    if bul('Sesle anlat', 3): dokun('^Kapat$')
    dokun('^Koç / Sekme'); time.sleep(3)
    if bul('^Anladım$|^Tamam$', 3): dokun('^Anladım$|^Tamam$', 3)
    resim('koc')
    sonuc('iki düğme de var', bul('Sesle yaz', 5) is not None and bul('Sesli sohbet', 5) is not None)
    sonuc('sesle yaza basınca önce açıklama', dokun('^Sesle yaz') and bul('Koçum sesini kaydetmez', 6) is not None)
    resim('aciklama')
    dokun('^Devam$'); time.sleep(2)
    resim('izin')
    sonuc('Android mikrofon izni', dokun('While using|Uygulamayı kullanırken|Only this time', 8))
    time.sleep(2)
    print('DİNLE', ' ~ '.join(t[:80] for t, _ in ekran()))
    resim('dikte')
    print('LOGCAT', sh('logcat -d | grep -i "speech\\|recogn\\|kocum/ses" | tail -15'))
    sonuc('sessizlikte ya da cevap vermeyen hizmette mikrofon kendiliğinden kapanır', bekle(lambda: bul('^Sesle yaz', 2), 45) is not None)
    resim('dikte-kapandi')
    print('DİNLE2', ' ~ '.join(t[:80] for t, _ in ekran()))
    # Konuşma yerine geçen söz.
    sh(f"mkdir -p /data/data/{P}/files; echo -n 'limit konusunu nasil calisayim' > /data/data/{P}/files/ses_sahte; chmod 666 /data/data/{P}/files/ses_sahte; chown $(stat -c %u:%g /data/data/{P}/app_flutter) /data/data/{P}/files /data/data/{P}/files/ses_sahte; restorecon -R /data/data/{P}/files")
    dokun('^Sesle yaz')
    sonuc('söylenen yazı kutusunda, gönderilmedi', bekle(lambda: bul('limit konusunu nasil calisayim', 2), 12) is not None and sql("SELECT COUNT(*) FROM koc_sohbet WHERE rol='ogrenci'") == '0')
    resim('dikte-yazi')
    if bul('^Dinlemeyi bitir', 3): dokun('^Dinlemeyi bitir'); time.sleep(4)
    dokun('^Gönder$'); time.sleep(6)
    if 'mInputShown=true' in sh('dumpsys input_method'): sh('input keyevent KEYCODE_BACK'); time.sleep(1)
    resim('dikte-gonderildi')
    n = sum(1 for _ in open('/tmp/sahte_api.log')) if os.path.exists('/tmp/sahte_api.log') else 0
    sh(f"echo -n 'sonra ne yapayim' > /data/data/{P}/files/ses_sahte; chmod 666 /data/data/{P}/files/ses_sahte; chown $(stat -c %u:%g /data/data/{P}/app_flutter) /data/data/{P}/files/ses_sahte")
    sh('logcat -c')
    sonuc('sesli sohbet açılıyor', dokun('^Sesli sohbet') and bul('^Dinliyorum|Düşünüyor|Konuşuyor', 8) is not None)
    resim('sesli-dinliyor')
    gorulen = set()
    t0 = time.time()
    while time.time() - t0 < 45:
        l = [t for t, _ in ekran()]
        gorulen |= {x for x in ('Dinliyorum', 'Düşünüyor', 'Konuşuyor', 'Mikrofon kapalı') for t in l if t.startswith(x)}
        if any('Önce tanımı oku' in t for t in l) and 'k' not in gorulen: resim('sesli-konusuyor'); gorulen.add('k')
        if 'Mikrofon kapalı' in gorulen: break
    print('SESLİ', gorulen, ' ~ '.join(l))
    print('TTS', sh('logcat -d | grep -i "tts\\|texttospeech\\|recogn" | tail -25'))
    resim('sesli-son')
    l = [json.loads(x)['govde'] for x in open('/tmp/sahte_api.log')]
    sonuc('sesli söz koça gitti, cevap sohbette', len(l) == n + 1 and 'Sesli konuşuyorsunuz' in json.dumps(l[-1], ensure_ascii=False) and sql("SELECT COUNT(*) FROM koc_sohbet WHERE metin LIKE 'sonra ne%'") == '1', len(l))
    evde()
    print('MİKROFON', sh(f'dumpsys audio | grep -i "recording\\|{P}" | tail -8'))
    ac(); time.sleep(2)
    sonuc('arkadan dönünce mikrofon kapalı', bul('Mikrofon kapalı', 6) is not None, [t for t, _ in ekran()][:8])
    dokun('^Kapat$'); time.sleep(2)
    sonuc('sohbete dönüldü', bul('Önce tanımı oku', 6) is not None)
    resim('sohbet')


def yaz(metin, bekle=6):
    sh('rm -f /sdcard/u.xml; uiautomator dump /sdcard/u.xml')
    a, b, c, e = [tuple(map(int, m)) for m in re.findall(r'class="android.widget.EditText"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', sh('cat /sdcard/u.xml'))][-1]
    sh(f'input tap {(a + c) // 2} {(b + e) // 2}'); time.sleep(1.5)
    sh(f'input text "{metin.replace(" ", "%s")}"'); time.sleep(1)
    dokun('^Gönder', 8); time.sleep(bekle)
    sh('input keyevent KEYCODE_BACK'); time.sleep(1)


def modeller():
    l = [json.loads(x)['govde'] for x in open('/tmp/sahte_api.log')] if os.path.exists('/tmp/sahte_api.log') else []
    return ['haiku' if 'haiku' in j['model'] else 'sonnet' if 'sonnet' in j['model'] else j['model'] for j in l if j['max_tokens'] >= 4000]


def harcama():
    dokun('^Koç / Sekme'); time.sleep(3)
    if bul('^Anladım$|^Tamam$', 3): dokun('^Anladım$|^Tamam$', 3)

    def gonder(metin):
        n = len(modeller()); yaz(metin); return modeller()[n:]

    def sec(ad):
        dokun('^Ayarlar', 8); time.sleep(2)
        var = bul('^En ucuz$', 5, kaydir=14) is not None
        r = var and dokun(f'^{ad}$'); time.sleep(2); resim('duzen-' + ad.split()[-1])
        print('AÇIKLAMA', [t[:160] for t, _ in ekran() if 'Haiku' in t or 'En iyisi' in t])
        dokun('^Geri$'); time.sleep(2)
        if bul('^Koç / Sekme', 3): dokun('^Koç / Sekme')
        time.sleep(2)
        return r
    m = gonder('biraz sikildim ya'); sonuc('Dengeli: günlük mesaj küçük model', m == ['haiku'], m)
    m = gonder('bugun okulda matematikte turev gorduk fizikte itme bitti'); sonuc('Dengeli: okulda işlenen güçlü model', m == ['sonnet'], m)
    m = gonder('okulum bitti'); sonuc('okulum bitti: telefon sorar, istek yok', m == [], m)
    resim('okulum-bitti'); print('EKRAN', ' ~ '.join(t[:100] for t, _ in ekran()))
    if bul('^Şimdi değil$|^Sonra$|^Kapat$', 2): dokun('^Şimdi değil$|^Sonra$|^Kapat$')
    if bul('Sesle anlat', 2): sh('input keyevent KEYCODE_BACK'); time.sleep(2)
    sonuc('En ucuz seçildi', sec('En ucuz'))
    m = gonder('yarin icin plan yapalim'); sonuc('En ucuz: plan da küçük model', bool(m) and set(m) == {'haiku'}, m)
    sonuc('Hep güçlü seçildi', sec('Hep güçlü'))
    m = gonder('canim sikiliyor biraz'); sonuc('Hep güçlü: günlük mesaj da güçlü', m == ['sonnet'], m)
    evde(); sh(f'am force-stop {P}'); ac(); dokun('^Koç / Sekme'); time.sleep(3)
    m = gonder('neyse bosver'); sonuc('seçim kapanıp açılınca kalıyor', m == ['sonnet'], m)
    resim('harcama-sohbet')


{'cikis': cikis, 'ses': ses, 'harcama': harcama, 'form': form}[sys.argv[2]]()
c = sh(f'logcat -d -b crash | grep -c {P}').strip()
sonuc('çökme yok', c in ('0', ''), c)
if c not in ('0', ''): print(sh('logcat -d -b crash | tail -40'))
print('HATALAR', d.hatalar)
sys.exit(1 if d.hatalar else 0)
