#!/usr/bin/env python3
"""Koçum'u Android emülatöründe gerçek dokunuşlarla dener (GitHub Actions).

  python3 tool/emulator/dene.py eski.apk yeni.apk

1. eski sürüm: kurulup açılınca bildirim izni isteniyor mu, telefona bir şey kuruluyor mu
2. yeni sürüm: izin sorusu, deneme bildirimi ve simgesi, uygulama kapalıyken sessiz (titreşim, flaş)
   ve kendi ses dosyasıyla alarm, Kapat, uzun vadeli görev, günün raporu, koçun yönergesi
Ekran görüntüleri RESIM: satırlarında, sonuçlar SONUC: satırlarında yazar.
"""
import base64, os, re, subprocess, sys, time
import xml.etree.ElementTree as ET

P = 'com.kocum.kocum'
hatalar = []


def adb(*a, ikili=False, sure=60):
    r = subprocess.run(['adb', *a], capture_output=True, timeout=sure)
    return r.stdout if ikili else (r.stdout + r.stderr).decode('utf8', 'replace')


def sh(k, **o):
    return adb('shell', k, **o)


def sonuc(ad, tamam, ek=''):
    print(f'SONUC: {"TAMAM" if tamam else "HATA "} {ad} {ek}', flush=True)
    if not tamam:
        hatalar.append(ad)


def resim(ad, kes=None):
    """[kes]: '1080x500+0+0' gibi tam boy parça (küçük ayrıntı için)."""
    try:
        open('/tmp/r.png', 'wb').write(adb('exec-out', 'screencap', '-p', ikili=True))
        subprocess.run(['convert', '/tmp/r.png', *(['-crop', kes, '+repage'] if kes else ['-resize', '360x']), '-colors', '64', '/tmp/r2.png'], check=True)
        b = base64.b64encode(open('/tmp/r2.png', 'rb').read()).decode()
        for i in range(0, len(b), 3000):
            print(f'RESIM:{ad}:{b[i:i + 3000]}')
        sys.stdout.flush()
    except Exception as e:
        print('resim alınamadı', ad, e)


def ekran():
    """(metin, merkez) listesi: hem Flutter hem sistem pencereleri."""
    for _ in range(4):
        sh('rm -f /sdcard/u.xml; uiautomator dump /sdcard/u.xml')
        x = sh('cat /sdcard/u.xml')
        i = x.find('<?xml')
        if i >= 0:
            try:
                kok = ET.fromstring(x[i:].encode())
            except ET.ParseError:
                time.sleep(1)
                continue
            l = []
            for n in kok.iter('node'):
                t = (n.get('text') or '') + '|' + (n.get('content-desc') or '')
                m = re.findall(r'\d+', n.get('bounds') or '')
                if t.strip('|') and len(m) == 4:
                    a, b, c, d = map(int, m)
                    l.append((t.strip('|').replace('\n', ' / '), ((a + c) // 2, (b + d) // 2)))
            return l
        time.sleep(1)
    return []


def bul(desen, sure=15, kaydir=0):
    son = time.time() + sure
    while True:
        l = ekran()
        # Emülatörün başka uygulaması takılırsa penceresi bizimkini örter.
        if any("isn't responding" in t for t, _ in l):
            for t, m in l:
                if t == 'Close app':
                    print('BAŞKA UYGULAMA TAKILDI', l[0][0], flush=True)
                    sh(f'input tap {m[0]} {m[1]}')
            time.sleep(2)
            continue
        for t, m in l:
            if re.search(desen, t):
                return t, m
        if kaydir > 0:
            sh('input swipe 540 1500 540 700 300')
            kaydir -= 1
        elif time.time() > son:
            return None
        time.sleep(.5)


def kutular():
    """Ekrandaki işaret kutularının (sol kenar, orta y) yerleri."""
    sh('rm -f /sdcard/u.xml; uiautomator dump /sdcard/u.xml')
    return [tuple(map(int, m)) for m in re.findall(r'checkable="true"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', sh('cat /sdcard/u.xml'))]


def dokun(desen, sure=15, kaydir=0):
    b = bul(desen, sure, kaydir)
    if not b:
        print('BULUNAMADI', desen, [t for t, _ in ekran()][:40], flush=True)
        return False
    sh(f'input tap {b[1][0]} {b[1][1]}')
    time.sleep(1)
    return True


def izin():
    return 'POST_NOTIFICATIONS: granted=true' in sh(f'dumpsys package {P}')


# KISA=1: önceki sürüm, sessiz alarm ve açılış ölçümü atlanır.
KISA = os.environ.get('KISA') == '1'


def alarmlar():
    """Bizim uygulamanın kurduğu, saati gelmemiş alarmlar."""
    return [s.strip() for s in sh('dumpsys alarm').splitlines() if P in s and re.search(r'(RTC|ELAPSED)\S* #|Alarm\{', s)]


def bildirimler():
    x = sh('dumpsys notification --noredact')
    return re.findall(r'NotificationRecord\([^)]*pkg=' + re.escape(P) + r'.*', x), x


def kur(apk):
    adb('uninstall', P)
    print(adb('install', apk, sure=180).strip()[-200:])


def ac():
    sh(f'monkey -p {P} -c android.intent.category.LAUNCHER 1')
    time.sleep(8)


def hosgeldin():
    if not dokun('Geç', 40):
        dokun('Başla', 5)
    # 10.7.0'dan beri son sayfa el sıkışmadır; bu denemede nöbet kapalı kalır.
    dokun('^Şimdi değil$', 4)
    time.sleep(3)


def acilis(ad):
    """Soğuk açılış süresi (Android'in ölçtüğü ilk çizim), yedi deneme."""
    t = []
    for _ in range(7):
        sh(f'am force-stop {P}')
        time.sleep(1.5)
        m = re.search(r'TotalTime: (\d+)', sh(f'am start -W -n {P}/.MainActivity'))
        if m:
            t.append(int(m[1]))
        time.sleep(3)
    t.sort()
    print(f'SONUC: BİLGİ {ad} soğuk açılış ms, orta {t[len(t) // 2] if t else None}', t, flush=True)


def eski(apk):
    print('==== ESKI SURUM')
    kur(apk)
    ac()
    resim('eski-ilk')
    hosgeldin()
    izin_penceresi = bul('Allow|İzin ver', 6)
    resim('eski-bugun')
    sonuc('eski: açılışta bildirim izni istenmiyor (hatanın nedeni)', izin_penceresi is None and not izin(), f'pencere={izin_penceresi} izin={izin()}')
    print('eski kurulu alarmlar:', alarmlar())
    acilis('eski')


def akis():
    """Bugün'deki işler: çalışma ekle, alarmına Evet de, ödev ekle, mavi tik ve koçun sorusu."""
    print('==== AKIS')
    sh(f'am force-stop {P}')
    ac()
    bosken = len(alarmlar())
    sonuc('çalışma ekleme açılıyor', dokun('Bugüne çalışma ekle', 10, kaydir=2))
    sh('input text Turev%stesti')
    time.sleep(1)
    resim('calisma-ekle')
    dokun('^Kaydet$')
    time.sleep(3)
    evet = bul('^Evet$', 15)
    # Sesli alarm Evet'e kadar kurulmaz (test/alarm); artan iki kayıt sessiz hatırlatma bildirimi ile
    # oturum sonu sorusudur.
    resim('alarm-onay')
    sonuc('alarm hazırlandı ama açılmadı, Evet/Hayır soruluyor', evet is not None and len(alarmlar()) <= bosken + 2, f'{bosken}->{len(alarmlar())}')
    dokun('^Evet$')
    time.sleep(3)
    sonuc('Evet deyince menü kapandı, alarm kuruldu', bul('^Evet$', 1) is None and any('RTC' in a for a in alarmlar()))
    sonuc('ödev ekleme açılıyor', dokun('Ödev ya da görev ekle', 5, kaydir=3))
    sh('input text Kimya%sfoyu')
    time.sleep(1)
    resim('odev-ekle')
    dokun('^Kaydet$')
    time.sleep(2)
    b = bul('Kimya foyu', 8, kaydir=2)
    resim('odev-listede')
    k = kutular()
    print('KUTULAR', k)
    if k:
        x1, y1, x2, y2 = k[-1]
        sh(f'input tap {(x1 + min(x2, x1 + 130)) // 2} {(y1 + y2) // 2}')
    elif b:
        sh(f'input tap 110 {b[1][1]}')
    time.sleep(4)
    resim('odev-tik')
    print('EKRAN', [t for t, _ in ekran()][:30])
    sonuc('işaretleyince koç o işi soruyor', bul('Kimya foyu.*(tamam|bitmiş)', 8) is not None)
    dokun('Şimdi değil', 3)
    sonuc('uzun vadeli görev ekleme açılıyor', dokun('Uzun vadeli görev ekle', 5, kaydir=4))
    sh('input text TYT%smatematigi%sbitir')
    time.sleep(1)
    resim('uzun-ekle')
    sh('input keyevent KEYCODE_BACK')  # klavye
    time.sleep(1)
    dokun('^Kaydet$')
    time.sleep(2)
    sonuc('uzun vadeli görev listede', bul('TYT matematigi bitir', 8, kaydir=2) is not None)
    resim('uzun-listede')
    dokun('TYT matematigi bitir')
    time.sleep(2)
    resim('uzun-sayfa')
    sh('input keyevent KEYCODE_BACK')
    sh(f'am force-stop {P}')
    ac()
    resim('bugun-rapor')
    sonuc('günün raporu Bugün\'ün başında', bul('Günün raporu|Okul bitti', 8) is not None)
    dokun('^Ayarlar')
    sonuc('koçun yönergesi açılıyor', dokun('Koçun yönergesi', 5, kaydir=8))
    time.sleep(2)
    resim('yonerge')
    print('EKRAN', [t[:200] for t, _ in ekran()][:12])
    sonuc('yönerge ekranda Türkçe', bul('Nasıl düşünürsün', 5) is not None and bul('Sıfırla', 3) is not None)
    sh('input keyevent KEYCODE_BACK')
    time.sleep(1)
    sh('input keyevent KEYCODE_BACK')
    time.sleep(1)
    for ad in ['Koç', 'Defter', 'Kitaplar', 'Deneme']:
        dokun(f'^{ad}( /|$)', 4)
        time.sleep(1.5)
        resim(f'sekme-{ad.lower().replace("ç", "c")}')


def alarm_ekrani():
    sonuc('alarmlar ekranı açılıyor', dokun('^Alarmlar( /|$)', 10, kaydir=4))
    time.sleep(2)


def alarm_cal(ad, sesli):
    """Bir dakika sonraki alarmı uygulama ölü ve ekran kilitliyken çaldırır, sesine, titreşimine, flaşına bakar."""
    dokun('1 dakika sonra', 10, kaydir=4)
    time.sleep(2)
    a = alarmlar()
    sonuc(f'{ad}: alarm telefona kuruldu', bool(a), str(a[:2])[:300])
    sh('logcat -c')
    sh('input keyevent KEYCODE_HOME')
    sh(f'kill -9 $(pidof {P})')
    time.sleep(1)
    kalan = sh(f'pidof {P}').strip()
    sonuc(f'{ad}: uygulamanın süreci öldü', not kalan, kalan)
    sh('input keyevent KEYCODE_SLEEP')
    calan = False
    for _ in range(50):
        time.sleep(2)
        s = sh(f'dumpsys activity services {P}')
        if 'KocumAlarmServisi' in s and 'isForeground=true' in s:
            calan = True
            break
    sonuc(f'{ad}: uygulama kapalıyken alarm çaldı', calan)
    ses = [x for x in sh('dumpsys audio').splitlines() if 'USAGE_ALARM' in x and 'state:started' in x]
    tit = sh('dumpsys vibrator_manager')
    time.sleep(3)
    flas = [x.strip() for x in sh('dumpsys media.camera').splitlines() if 'orch' in x]
    resim(f'alarm-{ad}')
    print('SES', ses[:3])
    print('FLAŞ', flas[-6:], [x[-160:] for x in sh('logcat -d | grep -i torch | tail -4').splitlines()])
    sonuc(f'{ad}: ses {"çalıyor" if sesli else "çalmıyor"}', bool(ses) == sesli, str(ses[:1])[:200])
    sonuc(f'{ad}: telefon titriyor', P in tit, str([x.strip()[:160] for x in tit.splitlines() if P in x][:2]))
    sonuc(f'{ad}: flaş yandı', any('turned on' in x or 'on for' in x for x in flas), str(flas[-2:])[:300])
    d = dokun('^Kapat$', 15)
    time.sleep(2)
    sonuc(f'{ad}: tek dokunuşla kapandı', d and 'KocumAlarmServisi' not in sh(f'dumpsys activity services {P}'))
    sh('input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard')
    time.sleep(1)


def yeni(apk):
    print('==== YENI SURUM')
    kur(apk)
    ac()
    hosgeldin()
    if bul('^Geç$', 1):
        sonuc('hoş geldin ekranı geçildi', False)
        sys.exit(1)
    p = bul('^Allow$|^İzin ver$', 25)
    resim('yeni-izin')
    sonuc('yeni: açılışta bildirim izni soruluyor', p is not None, str(p))
    if p:
        dokun('^Allow$|^İzin ver$')
        time.sleep(4)
    sonuc('yeni: izin verildi', izin())
    resim('yeni-bugun')
    sonuc('ayarlar açılıyor', dokun('^Ayarlar'))
    sonuc('bildirimler ekranı açılıyor', dokun('^Bildirimler( /|$)', 10, kaydir=4))
    time.sleep(3)
    resim('yeni-bildirimler')
    dokun('Bildirim dene')
    time.sleep(3)
    kayit, ham = bildirimler()
    sonuc('deneme bildirimi telefona düştü', bool(kayit), str(kayit[:2])[:300])
    print('SİMGE', [x.strip()[:160] for x in ham.splitlines() if 'icon=' in x and P in x][:4])
    resim('simge-ust-cubuk', '1080x140+0+0')
    sh('cmd statusbar expand-notifications')
    time.sleep(2)
    resim('yeni-bildirim-perdesi')
    b = bul('Koçum', 3)
    if b:
        resim('simge-perde', f'1080x260+0+{max(0, b[1][1] - 120)}')
    sh('cmd statusbar collapse')
    time.sleep(1)
    sh('input keyevent KEYCODE_BACK')
    time.sleep(1)
    alarm_ekrani()
    print('EKRAN', [t for t, _ in ekran()][:30])
    resim('alarmlar')
    sonuc('baştan iki alarm var, sesleri yok', bul('^Ders alarmı', 3) is not None and bul('Uyanma alarmı', 3) is not None and sum('Ses yok' in t for t, _ in ekran()) >= 2)
    # Sessiz alarm: titreşim ve flaş. Uygulama kapalı, ekran kilitli.
    if not KISA:
        alarm_cal('sessiz', False)
    # Kendi ses dosyası.
    adb('push', 'tool/android_ses/res/raw/kocum_gong.ogg', '/sdcard/Download/zilim.ogg')
    sh('content call --uri content://media --method scan_volume --arg external_primary')
    ac()
    dokun('^Ayarlar')
    alarm_ekrani()
    dokun('^Ders alarmı')
    dokun('^Ses( /|$)')
    time.sleep(1)
    resim('ses-listesi')
    dokun('Telefondan ses dosyası ekle')
    time.sleep(4)
    resim('dosya-secici')
    print('EKRAN', [t for t, _ in ekran()][:30])
    if not dokun('^zilim', 6):
        dokun('Show roots|Kökleri göster')
        time.sleep(2)
        print('KÖKLER', [t for t, _ in ekran()][:30])
        dokun('^Downloads|^İndirilenler')
        time.sleep(2)
        if not dokun('^zilim', 6):
            dokun('^Search')
            time.sleep(1)
            sh('input text zilim; input keyevent KEYCODE_ENTER')
            time.sleep(3)
            resim('dosya-arama')
            dokun('^zilim', 6)
    time.sleep(3)
    sonuc('kendi ses dosyası eklendi ve seçildi', bul('zilim.ogg', 8) is not None)
    resim('ders-alarmi')
    sh('input keyevent KEYCODE_BACK')
    time.sleep(1)
    alarm_cal('sesli', True)
    ac()
    resim('yeni-son')
    # İleri saatli bir alarm telefon yeniden başlayınca yeniden kuruluyor mu.
    dokun('^Ayarlar')
    alarm_ekrani()
    # Üç düğmeli gezinme çubuğu: en alttaki düğme çubuğun altında kalmamalı.
    sh('cmd overlay enable com.android.internal.systemui.navbar.threebutton')
    time.sleep(4)
    dokun('^Alarm ekle$')
    time.sleep(2)
    resim('yeni-alarm-ekle')
    dokun('^Kur$')
    time.sleep(2)
    once = [s for s in alarmlar() if s.startswith('RTC')]
    resim('yeni-alarm-listesi')
    akis()
    adb('reboot')
    adb('wait-for-device', sure=180)
    for _ in range(60):
        if sh('getprop sys.boot_completed').strip() == '1':
            break
        time.sleep(3)
    time.sleep(25)
    sh('input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard')
    sonra = [s for s in alarmlar() if s.startswith('RTC')]
    sonuc('telefon yeniden başlayınca alarm yeniden kuruldu', bool(once) and bool(sonra), f'önce={len(once)} sonra={len(sonra)}')
    ac()
    olum = sh(f'logcat -d -b crash | grep -A12 "{P}" | head -40')
    sonuc('çökme yok', not olum.strip(), olum[:1500])
    if not KISA:
        acilis('yeni')



if __name__ == '__main__':
    adb('wait-for-device')
    adb('root')
    time.sleep(3)
    adb('wait-for-device')
    sh('settings put global window_animation_scale 0; settings put global transition_animation_scale 0; settings put global animator_duration_scale 0')
    # Rapor gece verilmez: saat gündüze alınır.
    sh('settings put global hide_error_dialogs 1; settings put global auto_time 0; settings put system screen_off_timeout 600000; setprop persist.sys.timezone Europe/Istanbul; date 122809002026.00')
    print('SAAT', sh('date'))
    if not KISA:
        eski(sys.argv[1])
    yeni(sys.argv[2])
    print('SONUC: HATALAR', hatalar)
    sys.exit(1 if hatalar else 0)
