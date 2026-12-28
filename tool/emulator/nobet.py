#!/usr/bin/env python3
"""10.7.0'ın yeni parçalarını Android emülatöründe dener (GitHub Actions).

  python3 tool/emulator/nobet.py yeni.apk

İlk açılışta el sıkışma (sensör benzetimiyle sallama), günlük sorular ve formu, Koçun dosyaları, telefon
nöbeti: uygulama kapalıyken bildirim, flaş, tam sayfa; Koçum açıkken, ekran kapalıyken ve arada susması.
"""
import re, sys, time
import dene as d
from dene import P, adb, sh, sonuc, resim, bul, dokun, ekran, kur, ac, bildirimler


def flas_acik(sn=4):
    """[sn] saniye içinde flaş en az bir kez yandı mı (kamera servisi olay günlüğü)."""
    once = [x for x in sh('dumpsys media.camera').splitlines() if 'orch' in x]
    time.sleep(sn)
    sonra = [x for x in sh('dumpsys media.camera').splitlines() if 'orch' in x]
    return len(sonra) > len(once) or sonra != once, sonra[-3:]


def uyari():
    """Uyarı bildirimi görünüyor mu (5652) ve kaç kez gönderildi."""
    _, x = bildirimler()
    return bool(re.search(r'NotificationRecord\([^)]*pkg=' + re.escape(P) + r'[^\n]*id=5652', x))


def servis():
    return 'KocumNobetServisi' in sh(f'dumpsys activity services {P}')


def onde():
    m = re.search(r'topResumedActivity=.*? (\S+/\S+)', sh('dumpsys activity activities'))
    return m[1] if m else ''


def salla():
    for _ in range(4):
        for v in ('30:5:5', '-30:9:0'):
            adb('emu', 'sensor', 'set', 'acceleration', v)
            time.sleep(.2)
    adb('emu', 'sensor', 'set', 'acceleration', '0:9.8:0')


def main(apk):
    kur(apk)
    ac()
    dokun('^Geç$', 40)
    time.sleep(2)
    resim('el-sikisma')
    sonuc('ilk açılışta el sıkışma sayfası; Geç onu atlamıyor', bul('Koçunla anlaş', 10) is not None)
    salla()
    time.sleep(3)
    gecti = bul('Koçunla anlaş', 1) is None
    sonuc('telefon sallanınca anlaşıldı', gecti)
    if not gecti:
        dokun('Dokunarak onayla')
    dokun('^Allow$|^İzin ver$', 25)
    time.sleep(4)
    resim('nobet-izinleri')
    izinler = bul('Senin vereceğin izinler', 8, kaydir=1) is not None
    sonuc('anlaşınca eksik izinler için nöbet ekranı açılıyor', izinler)
    if izinler:
        sh('input keyevent KEYCODE_BACK')
    ac()
    resim('bugun-soru')
    if bul('Koçunla anlaş', 1):
        sonuc('anlaşma yeniden sorulmuyor', False)
        return
    # Okul çıkışından sonra en yakın olay okuldur; cevaplanınca sıradaki (uyku) hemen gelir.
    sonuc('koç okulu soruyor', bul('okulda', 10) is not None)
    dokun('^Cevapla$')
    time.sleep(2)
    resim('okul-formu')
    dokun('^Okul yoktu$')
    time.sleep(3)
    sonuc('ardından uykuyu soruyor', bul('uyudun|uyku', 10) is not None, str([t[:80] for t, _ in ekran()][:12]))
    dokun('^Cevapla$')
    time.sleep(2)
    resim('uyku-formu')
    dokun('15 dakika çok')
    dokun('^Kaydet$')
    time.sleep(3)
    resim('uyku-sonrasi')
    dokun('^Ayarlar')
    sonuc('Koçun dosyaları açılıyor', dokun('^Koçun dosyaları', 10, kaydir=3))
    time.sleep(2)
    resim('kocun-dosyalari')
    print('EKRAN', [t[:120] for t, _ in ekran()][:30])
    sonuc('uyku cevabı görevde görünüyor', bul('7 sa 15 dk', 5) is not None)
    dokun('^Uyku', 5, kaydir=2)
    time.sleep(2)
    resim('uyku-tablosu')
    sonuc('uyku tablosunda satır var', bul('7:15|7 sa 15', 5) is not None, str([t[:80] for t, _ in ekran()][:12]))
    sh(f'am force-stop {P}')

    # --- Nöbet ---
    ac()
    dokun('^Ayarlar')
    sonuc('telefon nöbeti ekranı açılıyor', dokun('^Telefon nöbeti', 5, kaydir=3))
    time.sleep(2)
    resim('nobet-ekrani')
    sh(f'am force-stop {P}')
    ac()
    sonuc('ödev ekleme açılıyor', dokun('Ödev ya da görev ekle', 8, kaydir=4))
    sh('input text Fizik%stesti')
    time.sleep(1)
    resim('odev-ekle')
    print('EKRAN', [t[:60] for t, _ in ekran()][:30])
    sh('input keyevent KEYCODE_BACK')  # klavye
    time.sleep(1)
    dokun('^Bitiş', 5)
    time.sleep(1)
    dokun('^30(,|$)', 5)
    resim('tarih')
    dokun('^(Tamam|TAMAM|OK)$', 5)
    time.sleep(1)
    dokun('^Kaydet$')
    time.sleep(4)
    sonuc('teslimi yakın ödev eklenince nöbet başladı', servis())
    time.sleep(8)
    sonuc('Koçum açıkken uyarmıyor', not uyari() and not flas_acik()[0])

    # İzinsiz: yalnız bildirim; flaş ve tam sayfa yok.
    sh('monkey -p com.android.chrome -c android.intent.category.LAUNCHER 1')
    time.sleep(14)
    f, ham = flas_acik()
    sonuc('izinler yokken yalnız bildirim geliyor', uyari() and not f and 'KocumNobetEkrani' not in onde(), f'bildirim={uyari()} flaş={f} önde={onde()}')
    resim('izinsiz-bildirim')
    sh(f'appops set {P} GET_USAGE_STATS allow; appops set {P} SYSTEM_ALERT_WINDOW allow')
    # Uygulama kapalı (geri tuşuyla değil, son uygulamalardan atılmış gibi) ve başka uygulama açık.
    sh('input keyevent KEYCODE_HOME')
    sh('am kill ' + P)
    sh('am start -a android.intent.action.VIEW -d content://com.android.contacts/contacts/ ; true')
    sh('monkey -p com.android.chrome -c android.intent.category.LAUNCHER 1')
    print('ÖNDE', onde())
    time.sleep(14)
    f, ham = flas_acik()
    resim('nobet-uyari')
    print('ÖNDE', onde(), 'FLAŞ', ham)
    sonuc('başka uygulamada flaş yanıp sönüyor', f, str(ham)[:300])
    sonuc('tam sayfa uyarı geldi', 'KocumNobetEkrani' in onde(), onde())
    sonuc('uyarı bildirimi geldi', uyari())
    # Sayfa kapatılıp uygulamaya dönülünce bildirim yinelenir.
    sh('input keyevent KEYCODE_BACK')
    t0 = time.time()
    yeni = 0
    son = None
    while time.time() - t0 < 50:
        _, x = bildirimler()
        m = re.search(r'NotificationRecord\([^)]*pkg=' + re.escape(P) + r'[^\n]*id=5652.*?mCreationTimeMs=(\d+)', x, re.S)
        if m and m[1] != son:
            son = m[1]
            yeni += 1
        time.sleep(2)
    resim('nobet-bildirim')
    sonuc('bildirim yineleniyor', yeni >= 3, f'50 saniyede {yeni}')
    sh('input keyevent KEYCODE_HOME')
    time.sleep(6)
    sonuc('ana ekranda susuyor', not uyari() and not flas_acik()[0])

    # Ekran kapalıyken susar.
    sh('monkey -p com.android.chrome -c android.intent.category.LAUNCHER 1')
    time.sleep(12)
    sonuc('uygulamaya dönünce yeniden uyarıyor', flas_acik()[0])
    sh('input keyevent KEYCODE_SLEEP')
    time.sleep(3)
    sonuc('ekran kapanınca hemen susuyor', not flas_acik()[0] and not uyari())
    sh('input keyevent KEYCODE_WAKEUP; wm dismiss-keyguard')
    time.sleep(2)

    # Süreç öldürülse de geri gelir (START_STICKY ya da 15 dakikalık alarm).
    pid = sh(f'pidof {P}').strip()
    sh(f'kill -9 {pid}')
    geri = None
    for i in range(30):
        time.sleep(2)
        if servis() and sh(f'pidof {P}').strip():
            geri = (i + 1) * 2
            break
    sonuc('süreç öldürülünce nöbet geri geldi', geri is not None, f'{geri} sn')

    # 10 dakika ara.
    sh('monkey -p com.android.chrome -c android.intent.category.LAUNCHER 1')
    time.sleep(12)
    if not dokun('^10 dakika ara$', 5):
        sh('cmd statusbar expand-notifications')
        time.sleep(2)
        dokun('10 dakika ara', 5)
        sh('cmd statusbar collapse')
    time.sleep(3)
    sonuc('10 dakika ara verince susuyor', not flas_acik(6)[0] and not uyari())

    # Ödev işaretlenince biter.
    ac()
    k = []
    for _ in range(6):
        k = d.kutular()
        if k:
            break
        sh('input swipe 540 1500 540 900 300')
        time.sleep(1)
    time.sleep(1)
    k = d.kutular()
    resim('odev-listede')
    print('KUTULAR', k)
    if k:
        x1, y1, x2, y2 = k[-1]
        sh(f'input tap {(x1 + min(x2, x1 + 130)) // 2} {(y1 + y2) // 2}')
    bitti = None
    for i in range(10):
        time.sleep(1)
        if not servis():
            bitti = i + 1
            break
    resim('odev-bitti')
    sonuc('ödev işaretlenince nöbet bitti', bitti is not None, f'{bitti} sn')
    olum = sh(f'logcat -d -b crash | grep -A12 "{P}" | head -40')
    sonuc('çökme yok', not olum.strip(), olum[:1500])


if __name__ == '__main__':
    adb('wait-for-device')
    adb('root')
    time.sleep(3)
    adb('wait-for-device')
    # Salı 17:30: programsız okul çıkışı 16:00 + 60 dk geçti.
    sh('settings put global window_animation_scale 0; settings put global transition_animation_scale 0; settings put global animator_duration_scale 0')
    sh('settings put global hide_error_dialogs 1; settings put global auto_time 0; settings put system screen_off_timeout 600000; cmd alarm set-timezone Europe/Istanbul; setprop persist.sys.timezone Europe/Istanbul; date 122917302026.00')
    print('SAAT', sh('date'))
    main(sys.argv[1])
    print('SONUC: HATALAR', d.hatalar)
    sys.exit(1 if d.hatalar else 0)
