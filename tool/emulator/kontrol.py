#!/usr/bin/env python3
"""Uygulama kapalıyken kontrol, uygulama engeli ve titreşim: Android emülatöründe (GitHub Actions).

  python3 tool/emulator/kontrol.py yeni.apk kontrol|kontrol2|seyrek|engel

`kontrol`: uygulama son uygulamalardan atılmışken koçun mesajı; ekran kapalı, pil tasarrufu, derin uyku,
ağ yok, uygulama tam o sırada açılınca, telefon yeniden başlayınca. `seyrek`: uzun süredir açılmayan uygulama. `engel`: seçili uygulamadan çıkarma hızı, sürekli titreşim, el sıkışma.
Gecikme, telefonun kurduğu an ile işin başladığı an arasıdır (logcat KocumKontrol).
"""
import json, os, re, subprocess, sys, threading, time
import dene as d
from dene import P, adb, sh, sonuc, resim, bul, dokun, ekran, kur, ac, bildirimler

SUNUCU = None
DB = f'/data/data/{P}/app_flutter/kocum.sqlite'


def sql(q):
    return sh(f'sqlite3 {DB} "{q}"').strip()


def istekler():
    try:
        return [json.loads(x) for x in open('/tmp/sahte_api.log')]
    except FileNotFoundError:
        return []


def gunluk():
    return re.findall(r'KocumKontrol: (.*)', sh('logcat -d -s KocumKontrol:I'))


def tercih():
    x = sh(f'cat /data/data/{P}/shared_prefs/kocum_kontrol.xml')
    m = re.search(r'name="sonraki" value="(\d+)"', x)
    return int(m[1]) // 1000 if m else None


def saat(ts):
    return sh(f'date -d @{ts} +%d.%H:%M:%S').strip() if ts else None


def bildirim_metni():
    _, x = bildirimler()
    m = re.search(r'NotificationRecord\([^)]*pkg=' + re.escape(P) + r'[^\n]*id=5210.*?android\.text=\S* \((.*?)\)\n', x, re.S)
    return m[1] if m else None


def surec():
    return sh(f'pidof {P}').strip()


def at():
    """Uygulamayı son uygulamalardan kaldırır (öğrencinin yukarı kaydırması: Android görevi siler)."""
    sh('input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME')
    time.sleep(1)
    for n in re.findall(r'\* Recent #\d+: Task\{\w+ #(\d+)[^\n]*' + re.escape(P), sh('dumpsys activity recents')):
        sh(f'am stack remove {n}')
    bekle(lambda: not surec(), 8)
    kaldi = P in sh('dumpsys activity recents | grep "Recent #"')
    return not kaldi


def tarih(gun, saat_, dk, sn=0):
    """gun: 2026-12-29'dan bu yana geçen gün."""
    t = time.gmtime(time.mktime(time.strptime('2026-12-29', '%Y-%m-%d')) + gun * 86400 + 43200)
    sh(f'date {t.tm_mon:02}{t.tm_mday:02}{saat_:02}{dk:02}{t.tm_year}.{sn:02}')


def bekle(kosul, sn):
    t0 = time.time()
    while time.time() - t0 < sn:
        r = kosul()
        if r:
            return r, time.time() - t0
        time.sleep(1)
    return None, sn


def donus(ad, gun, hazirla=lambda: None, hazir_metin=False, sinir=150):
    """[gun] günü 16:30'da (programsız okul çıkışı + 30 dk) uygulama kapalıyken mesaj gelmeli."""
    tarih(gun, 16, 26)
    bekle(lambda: tercih() and saat(tercih()) == sh('date +%d').strip() + '.16:30:00', 100)
    print('KURULU', saat(tercih()), 'şimdi', sh('date').strip(), flush=True)
    n = len(istekler())
    sh('cmd notification cancel_all 2>/dev/null; service call notification 1 >/dev/null')
    sh('logcat -c')
    hazirla()
    tarih(gun, 16, 28, 30)
    m, sure = bekle(lambda: any('ne=donus' in x for x in gunluk()), sinir)
    g = gunluk()
    gec = [int(x) for x in re.findall(r'gecikme_sn=(-?\d+)', ' '.join(g))]
    metin = bildirim_metni()
    print('GÜNLÜK', g, 'METİN', metin, flush=True)
    istek = len(istekler()) - n
    # arayuz=false: işi uygulamanın ekranı değil, telefonun uyandırdığı ekransız kontrol yaptı.
    kapali = 'arayuz=false' in ' '.join(g)
    tamam = kapali and bool(m) and metin is not None and (('Sahte' not in metin and istek == 0) if hazir_metin else ('Sahte' in metin and istek == 1))
    sonuc(f'{ad}: koçun mesajı kapalıyken geldi', tamam, f'gecikme {gec} sn, istek {istek}, uygulama kapalı {kapali}, saat {sh("date +%H:%M:%S").strip()}, sıradaki {saat(tercih())}')
    return tamam


def basla(apk):
    kur(apk)
    sh(f'pm grant {P} android.permission.POST_NOTIFICATIONS; appops set {P} GET_USAGE_STATS allow; appops set {P} SYSTEM_ALERT_WINDOW allow')
    global SUNUCU
    SUNUCU = subprocess.Popen([sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'sahte_api.py'), 'sunucu'])
    ac()


def odev_ekle(gun_ts):
    sql(f"INSERT INTO yapilacaklar (id, baslik, tur, durum, kaynak, son_tarih, created_at, updated_at) VALUES ('emu{gun_ts}', 'Fizik testi', 'odev', 'acik', 'ben', {gun_ts}, 1798500000, 1798500000)")


def kontrol(apk):
    tarih(0, 16, 20)
    basla(apk)
    d.hosgeldin()
    time.sleep(4)
    sonuc('kontrol kuruldu: okuldan yarım saat sonra', bool(tercih()) and saat(tercih()).endswith('16:30:00'), str(saat(tercih())))
    # Ölçülecek kullanım.
    sh('monkey -p com.android.chrome -c android.intent.category.LAUNCHER 1')
    time.sleep(35)
    sonuc('uygulama son uygulamalardan atıldı, süreç yok', at() and not surec(), surec())
    odev_ekle(int(sh('date -d "2026-12-30 00:00:00" +%s').strip()))
    print('ÖDEV', sql('SELECT baslik, durum FROM yapilacaklar'))

    donus('ekran açık', 0)
    if istekler():
        print('İSTEK', istekler()[-1])
        sonuc('istekte ölçülen telefon ve ödev var, anahtar güvenli depodan', 'Fizik testi' in istekler()[-1]['mesaj'] and 'Bugün telefon' in istekler()[-1]['mesaj'] and istekler()[-1]['anahtar'] == '0000')
    sh('cmd statusbar expand-notifications')
    time.sleep(2)
    resim('mesaj-bildirimi')
    # Dokununca sohbet açılır, mesaj bir kez durur.
    dokun('Sahte koç mesajı', 5)
    time.sleep(8)
    resim('mesaj-sohbette')
    adet = sql("SELECT COUNT(*) FROM koc_sohbet WHERE metin LIKE 'Sahte%'")
    sonuc('bildirime dokununca sohbette bir kez', adet == '1' and bul('Sahte koç mesajı', 8) is not None, adet)
    at()

    donus('ekran kapalı', 1, lambda: sh('input keyevent KEYCODE_SLEEP'))
    donus('pil tasarrufu açık, ekran kapalı', 2, lambda: sh('dumpsys battery unplug; cmd power set-mode 1; input keyevent KEYCODE_SLEEP'))
    print('PİL', sh('dumpsys power | grep -i "mLowPower\\|mBatterySaver.*nabled" | head -3'))
    donus('derin uyku (doze) ve pil tasarrufu', 6, lambda: print('DOZE', sh('input keyevent KEYCODE_SLEEP; dumpsys deviceidle force-idle').strip()))
    sh('dumpsys deviceidle unforce; cmd power set-mode 0; dumpsys battery reset; input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard')
    cokme()


def kontrol2(apk):
    tarih(0, 16, 20)
    basla(apk)
    d.hosgeldin()
    time.sleep(4)
    at()
    # Koç yazarken uygulama açılıyor: iki motor aynı veritabanını açmaz, çökme olmaz, mesaj kaybolmaz.
    open('/tmp/sahte_bekle', 'w').write('12')
    tarih(8, 16, 26)
    bekle(lambda: tercih() and saat(tercih()) == sh('date +%d').strip() + '.16:30:00', 100)
    sh('logcat -c')
    n = len(istekler())
    tarih(8, 16, 28, 30)
    bekle(lambda: len(istekler()) > n, 120)
    t0 = time.time()
    sh(f'am start -W -n {P}/.MainActivity')
    acildi = time.time() - t0
    os.remove('/tmp/sahte_bekle')
    time.sleep(6)
    resim('kontrol-surerken-acildi')
    sonuc('koç yazarken uygulama açılınca çakışma yok', any('uygulama açıldı' in x for x in gunluk()) and len(ekran()) > 3, f'{gunluk()} açılış {acildi:.1f} sn')
    tarih(8, 16, 31)
    at()
    m, s = bekle(lambda: any('ne=donus' in x for x in gunluk()), 260)
    sonuc('yarıda kalan mesaj uygulama kapanınca yeniden yazıldı', bool(m), f'{s:.0f} sn {gunluk()}')

    # Telefon yeniden başlıyor; uygulama hiç açılmıyor.
    tarih(9, 16, 0)
    time.sleep(3)
    adb('reboot')
    time.sleep(15)
    adb('wait-for-device', sure=180)
    bekle(lambda: sh('getprop sys.boot_completed').strip() == '1', 180)
    adb('root')
    time.sleep(4)
    adb('wait-for-device')
    time.sleep(20)
    sh('input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard')
    sonuc('yeniden başlayınca kontrol yeniden kuruldu', 'kocum.kontrol.VAKIT' in sh('dumpsys alarm'))
    donus('telefon yeniden başladıktan sonra', 9)
    donus('ağ yok', 13, lambda: sh('cmd connectivity airplane-mode enable'), hazir_metin=True, sinir=200)
    cokme()


def seyrek(apk):
    """Uzun süredir açılmayan uygulama ("seyrek" kova) + pil tasarrufu + pilde."""
    tarih(0, 16, 20)
    basla(apk)
    d.hosgeldin()
    time.sleep(4)
    at()
    donus('seyrek kullanılan uygulama, ekran kapalı', 1, lambda: sh(f'dumpsys battery unplug; am set-standby-bucket {P} rare; input keyevent KEYCODE_SLEEP'))
    donus('seyrek, pil tasarrufu, derin uyku', 2, lambda: print('KOVA', sh(f'cmd power set-mode 1; am set-standby-bucket {P} rare; input keyevent KEYCODE_SLEEP; dumpsys deviceidle force-idle; am get-standby-bucket {P}').split()))
    cokme()


def titresim():
    x = sh('dumpsys vibrator_manager')
    # Biçim sürüme göre değişir: süren titreşim "status: running" ya da "current vibration" bölümünde uygulamanın adıyla durur.
    m = re.search(r'(?i)current ?vibration:?(.*?)(\n\s*\n|\n\s*(?:mNextVibration|NextVibration|next vibration|Recent|mPrevious)|$)', x, re.S)
    s = m[1] if m else ''
    return ('null' not in s[:40] and P in s), s.strip()[:300]


def onde():
    m = re.search(r'topResumedActivity=.*? (\S+/\S+)', sh('dumpsys activity activities'))
    return m[1] if m else ''


def engel(apk):
    tarih(0, 17, 30)
    basla(apk)
    for _ in range(3):
        dokun('^Geç$', 40)
        if bul('Koçunla anlaş', 5):
            break
    time.sleep(2)
    resim('el-sikisma')
    ham = sh('dumpsys vibrator_manager')
    print('TİTREŞİM MOTORU', re.findall(r'(?:mVibratorIds|Vibrator ids|capabilities)[^\n]*', ham)[:4], ham[:1500])
    # Arka planda kesintisiz sallanırken ekran ve titreşim ölçülür (yarıda bir ara: el ortaya döner).
    sallaniyor = threading.Event()
    sallaniyor.set()

    def salla():
        i = 0
        while sallaniyor.is_set():
            adb('emu', 'sensor', 'set', 'acceleration', '30:5:5' if i % 2 else '-30:9:0')
            i += 1
            time.sleep(.12)
        adb('emu', 'sensor', 'set', 'acceleration', '0:9.8:0')

    t = threading.Thread(target=salla)
    t.start()
    ornek = [titresim() for _ in range(4)]
    ham = sh('dumpsys vibrator_manager')
    print('TİTREŞİM HAM', [l.strip()[:300] for l in ham.splitlines() if P in l or 'urrent' in l or 'unning' in l][:12])
    resim('el-sallanirken')
    gitti, _ = bekle(lambda: bul('Koçunla anlaş', 0) is None, 20)
    sallaniyor.clear()
    t.join()
    print('TİTREŞİM', ornek)
    sonuc('sallarken telefon titriyor (Android titreşimi başlattı)', any(o[0] for o in ornek), str([o[0] for o in ornek]))
    time.sleep(3)
    sonuc('sallayınca anlaşıldı', bul('Koçunla anlaş', 2) is None)
    time.sleep(3)
    # Uydurma program doğrudan veritabanına: salı 17:00–18:00 ve 18:10–20:00 ders.
    sh(f'am force-stop {P}')
    for k, a, b in (('d1', 1020, 1080), ('d2', 1090, 1200)):
        print(sql(f"INSERT INTO takvim_kalemleri (id, tur, baslik, gunler, baslangic_dk, bitis_dk, kaynak, created_at, updated_at) VALUES ('{k}', 'ders', 'Deneme dersi', 2, {a}, {b}, 'ben', 1798500000, 1798500000)"))
    ayar_yaz({'acik': True, 'engelli': {C: 'Chrome', 'com.android.settings': 'Ayarlar', 'com.google.android.apps.messaging': 'Mesajlar'}})
    ac()
    dokun('^Ayarlar')
    dokun('^Odak modu ve', 5, kaydir=3)
    time.sleep(2)
    resim('odak-ekrani')
    e = [t for t, _ in ekran()]
    sonuc('odak ekranı: seçilen uygulama ve eksik saatler', any('Chrome' in t for t in e) and any('DYK saatlerin takvimde yok' in t for t in e), str([t[:70] for t in e][:16]))
    sonuc('uygulama atıldı', at())
    sh('logcat -c')
    kac, titrek = 0, 0
    for i in range(8):
        chrome()
        ok, _ = bekle(lambda: 'KocumNobetEkrani' in onde(), 8)
        kac += bool(ok)
        titrek += titresim()[0]
        if i == 0:
            time.sleep(1)
            resim('odak-kapatti')
        if i % 2:
            sh('input keyevent KEYCODE_HOME')
        time.sleep(1)
    ms = [int(x) for x in re.findall(r'cikarildi com.android.chrome ms=(\d+)', sh('logcat -d -s KocumNobet:I'))]
    sonuc('odak modu: seçili uygulama 8 açılışta 8 kez kapatıldı', kac == 8, f'{kac}/8, ms {ms}')
    x = sh('dumpsys notification --noredact')
    k = re.search(r"mId='kocum_odak'.*", x)
    sonuc('bildirim geldi, kanalı sessiz, titreşim yok', 'Chrome şimdi kapalı' in x and k is not None and 'mImportance=2' in k[0] and 'mVibrationEnabled=false' in k[0] and titrek == 0, f'{k and k[0][:300]} titreşim {titrek}')
    chrome()
    bekle(lambda: 'KocumNobetEkrani' in onde(), 8)
    sh('input keyevent KEYCODE_BACK')
    time.sleep(1)
    sonuc('geri tuşu uygulamaya değil ana ekrana döner', 'chrome' not in onde(), onde())
    sh('am start -a android.settings.SETTINGS')
    time.sleep(4)
    sonuc('Ayarlar listede olsa da kapatılmaz', 'settings' in onde().lower(), onde())
    sh('am start -a android.intent.action.SENDTO -d sms:5551234')
    time.sleep(4)
    sonuc('Mesajlar listede olsa da kapatılmaz', 'messaging' in onde(), onde())
    sh('input keyevent KEYCODE_HOME')
    # Gelen arama sürerken kimse çıkarılmaz.
    adb('emu', 'gsm', 'call', '5551234')
    time.sleep(4)
    chrome()
    time.sleep(4)
    kip = re.search(r'mode.*?(MODE_\w+|= ?\d)', sh('dumpsys audio | grep -i "mode"'))
    sonuc('arama çalarken uygulama kapatılmaz', 'chrome' in onde() or 'incall' in onde().lower(), f'{onde()} {kip and kip[0]}')
    adb('emu', 'gsm', 'cancel', '5551234')
    ok, s_ = bekle(lambda: 'KocumNobetEkrani' in onde(), 15)
    sonuc('arama bitince yeniden kapatıldı', bool(ok) or 'chrome' not in onde(), f'{s_:.0f} sn {onde()}')
    # Teneffüs, sonra ders başlar.
    tarih(0, 18, 2)
    time.sleep(3)
    chrome()
    time.sleep(6)
    sonuc('teneffüste uygulama açık kalır', 'chrome' in onde(), onde())
    tarih(0, 18, 9, 50)
    ok, s_ = bekle(lambda: 'KocumNobetEkrani' in onde(), 40)
    sonuc('ders başlayınca açık uygulama kapandı', bool(ok), f'{s_:.0f} sn (ders 10. saniyede başladı)')
    # Ara: kapatma da durur.
    dokun('^10 dakika ara$', 5)
    time.sleep(1)
    chrome()
    time.sleep(6)
    sonuc('10 dakika arada uygulama açılabiliyor', 'chrome' in onde(), onde())
    # Hafta sonu sabahı.
    sh('input keyevent KEYCODE_HOME')
    tarih(4, 9, 0)
    time.sleep(5)
    chrome()
    ok, _ = bekle(lambda: 'KocumNobetEkrani' in onde(), 10)
    sonuc('cumartesi 09:00: kapatıldı', bool(ok), onde())
    if not ok:
        print('NEDEN', sh('date').strip(), sh(f'dumpsys activity services {P} | grep -E "ServiceRecord|isForeground"'), sh('dumpsys audio | grep -iE "mode owner|mMode|Audio mode" | head -4'), sh('logcat -d | grep -i "kocum" | tail -25'))
        ok, s_ = bekle(lambda: 'KocumNobetEkrani' in onde(), 60)
        print('SONRA', bool(ok), s_, onde())
    tarih(4, 12, 0, 5)
    time.sleep(5)
    sh('input keyevent KEYCODE_HOME')
    chrome()
    time.sleep(6)
    sonuc('cumartesi 12:00\'den sonra açılıyor', 'chrome' in onde(), onde())

    # Odak saatleri dışında, koçla kararlaştırılan saatte nöbet uyarısı: sürekli titreşim.
    sh(f'am force-stop {P}')
    tarih(5, 17, 30)
    print(sql("INSERT INTO oturum_planlari (id, gun, baslangic_dk, bitis_dk, ne, durum, kaynak, created_at, updated_at) VALUES ('emup', '2027-01-03', 1020, 1200, 'Turev testi', 'planli', 'ben', 1798500000, 1798500000)"))
    ayar_yaz({'acik': True, 'flas': False})
    sh(f'rm /data/data/{P}/shared_prefs/kocum_nobet.xml')
    ac()
    at()
    sh('dumpsys battery unplug; cmd power set-mode 1')
    chrome()
    time.sleep(12)
    ornek = []
    for _ in range(12):
        ornek.append(titresim()[0])
        time.sleep(1)
    print('TİTREŞİM', ornek, titresim())
    sonuc('nöbet uyarısı kesilmeden titriyor (pil tasarrufu açık)', sum(ornek) >= 10, f'{sum(ornek)}/12')
    sh('input keyevent KEYCODE_SLEEP')
    time.sleep(3)
    sonuc('ekran kapanınca titreşim durdu', not titresim()[0], titresim()[1])
    cokme()


def yeniden_baslat():
    """Android'i saat ayarlıyken yeniden başlatır: kullanım kaydı günlerce ileri atlanmış saatle bozulmasın."""
    sh('setprop sys.boot_completed 0; stop; sleep 3; start')
    bekle(lambda: sh('getprop sys.boot_completed').strip() == '1', 180)
    time.sleep(15)
    sh('input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard; input keyevent KEYCODE_HOME')
    print('SAAT', sh('date').strip())


def haftasonu(apk):
    """Cumartesi sabahı odak modu; 12:00 kendiliğinden geçilir. Pazar: kararlaştırılan saatte nöbet titreşimi."""
    tarih(4, 8, 50)
    yeniden_baslat()
    basla(apk)
    d.hosgeldin()
    time.sleep(3)
    sh(f'am force-stop {P}')
    ayar_yaz({'acik': False, 'engelli': {C: 'Chrome'}})
    ac()
    at()
    sh('logcat -c')
    kac = 0
    for i in range(6):
        chrome()
        ok, _ = bekle(lambda: 'KocumNobetEkrani' in onde(), 10)
        kac += bool(ok)
        sh('input keyevent KEYCODE_HOME')
        time.sleep(1)
    ms = [int(x) for x in re.findall(r'cikarildi com.android.chrome ms=(\d+)', sh('logcat -d -s KocumNobet:I'))]
    sonuc('cumartesi sabahı 6 açılışta 6 kez kapatıldı', kac == 6, f'{kac}/6, ms {ms}')
    tarih(4, 11, 59, 40)
    time.sleep(3)
    chrome()
    ok, _ = bekle(lambda: 'KocumNobetEkrani' in onde(), 10)
    sonuc('11:59: hâlâ kapatılıyor', bool(ok), sh('date +%H:%M:%S').strip())
    bekle(lambda: sh('date +%H').strip() == '12', 30)
    time.sleep(3)
    sh('input keyevent KEYCODE_HOME')
    chrome()
    time.sleep(8)
    sonuc('12:00 geçince açılıyor', 'chrome' in onde(), onde() + ' ' + sh('date +%H:%M:%S').strip())

    sh(f'am force-stop {P}')
    tarih(5, 17, 30)
    yeniden_baslat()
    print(sql("INSERT INTO oturum_planlari (id, gun, baslangic_dk, bitis_dk, ne, durum, kaynak, created_at, updated_at) VALUES ('emup', '2027-01-03', 1020, 1200, 'Turev testi', 'planli', 'ben', 1798500000, 1798500000)"))
    ayar_yaz({'acik': True, 'flas': False})
    ac()
    at()
    sh('dumpsys battery unplug; cmd power set-mode 1')
    chrome()
    time.sleep(12)
    ornek = [titresim()[0] or time.sleep(1) or False for _ in range(12)]
    sonuc('nöbet uyarısı kesilmeden titriyor (pil tasarrufu açık)', sum(ornek) >= 10, f'{sum(ornek)}/12')
    sh('input keyevent KEYCODE_SLEEP')
    time.sleep(3)
    sonuc('ekran kapanınca titreşim durdu', not titresim()[0], titresim()[1])
    cokme()


C = 'com.android.chrome'


def chrome():
    sh(f'monkey -p {C} -c android.intent.category.LAUNCHER 1')


def ayar_yaz(a):
    j = json.dumps(a).replace('"', '\\"')
    print(sql(f"INSERT OR REPLACE INTO app_meta (meta_key, meta_value) VALUES ('nobet.ayar', '{j}')"))


def cokme():
    olum = sh(f'logcat -d -b crash | grep -A12 "{P}" | head -40')
    sonuc('çökme yok', not olum.strip(), olum[:1500])


if __name__ == '__main__':
    adb('wait-for-device')
    adb('root')
    time.sleep(3)
    adb('wait-for-device')
    sh('settings put global window_animation_scale 0; settings put global transition_animation_scale 0; settings put global animator_duration_scale 1')
    sh('settings put global hide_error_dialogs 1; settings put global auto_time 0; settings put global auto_time_zone 0; cmd time_zone_detector set_auto_detection_enabled false; settings put system screen_off_timeout 600000; cmd alarm set-timezone Europe/Istanbul; setprop persist.sys.timezone Europe/Istanbul; locksettings set-disabled true')
    {'kontrol': kontrol, 'kontrol2': kontrol2, 'seyrek': seyrek, 'engel': engel, 'haftasonu': haftasonu}[sys.argv[2]](sys.argv[1])
    if SUNUCU:
        SUNUCU.kill()
    print('SAAT DİLİMİ', sh('getprop persist.sys.timezone; date').split())
    print('SONUC: HATALAR', d.hatalar)
    sys.exit(1 if d.hatalar else 0)
