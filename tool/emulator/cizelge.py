#!/usr/bin/env python3
"""Günlük çizelge: Android emülatöründe (GitHub Actions). Bütün veriler uydurmadır, Claude'a çıkılmaz.

  python3 tool/emulator/cizelge.py eski.apk yeni.apk

1. eski sürüm (10.8.0): uydurma kayıtlar, uygulamanın kendi yedeği alınır
2. yeni sürüm: kaldır, kur, yedekten geri yükle; kayıtlar çizelgede mi
3. derse işlenen yazılır, çalışma eklenir, düzeltilir, silinir
4. sahte Claude: istekte çizelge var mı, koçun yazdığı çizelgede görünür mü
"""
import atexit, json, os, re, subprocess, sys, time
import dene as d
from dene import P, adb, sh, sonuc, resim, bul, ekran, kur, ac


def dokun(desen, sure=15, kaydir=0):
    """Kaydırma durduktan sonra yeri yeniden okunur; yoksa dokunuş kayan listenin yanlış yerine gider."""
    if bul(desen, sure, kaydir) and kaydir:
        time.sleep(1.5)
    return d.dokun(desen, 5 if kaydir else sure)


def alana_yaz(n, metin):
    """Ekrandaki n. yazı alanına dokunup yazar (Flutter alanlarında ipucu metni ağaçta görünmez)."""
    sh('rm -f /sdcard/u.xml; uiautomator dump /sdcard/u.xml')
    l = [tuple(map(int, m)) for m in re.findall(r'class="android.widget.EditText"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', sh('cat /sdcard/u.xml'))]
    print('ALANLAR', l)
    if l:
        a, b, c, e = l[n]
        sh(f'input tap {(a + c) // 2} {(b + e) // 2}')
        time.sleep(1.5)
    yaz(metin)


def araclar():
    dokun('^Ayarlar')
    for _ in range(3):
        dokun('^Araçlar /', 10, kaydir=6)
        if bul('^Analiz /', 4):
            return True
    return False

DB = f'/data/data/{P}/app_flutter/kocum.sqlite'


def sql(q):
    return sh(f'sqlite3 {DB} "{q}"').strip()


def kapat():
    sh(f'am force-stop {P}')
    time.sleep(1)


def cizelge_ac():
    kapat()
    ac()
    sonuc('Araçlar açılıyor', araclar())
    return dokun('^Günlük çizelge', 10, kaydir=6)


def yaz(metin):
    sh(f'input text "{metin}"')
    time.sleep(1)


def main(eski, yeni):
    adb('root')
    time.sleep(3)
    adb('wait-for-device')
    sh('settings put global auto_time 0; settings put global auto_time_zone 0; setprop persist.sys.timezone Europe/Istanbul; settings put system time_12_24 24')
    sh('date 122220302026.00')  # salı 20:30
    s = subprocess.Popen([sys.executable, 'tool/emulator/sahte_api.py', 'sunucu'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    atexit.register(s.kill)

    # --- 1. eski sürüm
    kur(eski)
    ac()
    d.hosgeldin()
    dokun('^Allow$|^İzin ver$', 10)
    kapat()
    print('SEMA eski', sql('PRAGMA user_version'))
    sonuc('eski sürüm şema 35', sql('PRAGMA user_version') == '35')
    s = 1792000000
    gun = int(sh("date -d '2026-12-22 00:00:00' +%s").strip())
    for q in [
        *[f"INSERT INTO takvim_kalemleri (id,tur,baslik,gunler,baslangic_dk,bitis_dk,created_at,updated_at) VALUES ('{i}','{t}','{b}',127,{x},{y},{s},{s})"
          for i, t, b, x, y in [('t1', 'ders', 'Fizik', 540, 580), ('t2', 'ders', 'Kimya', 590, 630), ('t3', 'ders', 'DYK Biyoloji', 930, 1000), ('t4', 'etut', 'Aksam etudu', 1110, 1160)]],
        f"INSERT INTO okulda_islenen (id,tarih,ders,konu,kaynak,yer,created_at,updated_at) VALUES ('o1',{gun},'Kimya','Mol','ben','okul',{s},{s})",
        f"INSERT INTO okulda_islenen (id,tarih,ders,konu,kaynak,yer,created_at,updated_at) VALUES ('o2',{gun},'Biyoloji','Hucre','ben','dyk',{s},{s})",
        f"INSERT INTO oturum_planlari (id,gun,baslangic_dk,bitis_dk,takvim_id,ne,durum,created_at,updated_at) VALUES ('p1','2026-12-22',1110,1160,'t4','Foy','tamam',{s},{s})",
        f"INSERT INTO koc_cizelge (id,baslangic,bitis,tur,aciklama,kaynak,guven,created_at) VALUES ('c1',{gun + 17 * 3600},{gun + 18 * 3600},'calisma','Eski blok','ogrenci_dedi',2,{s})",
        f"INSERT INTO study_sessions (id,status,started_at,ended_at) VALUES ('s1','completed',{gun + 68400 + 1800},{gun + 68400 + 3600})",
        "INSERT INTO session_items (id,session_id,label,pages,sort_order,subject,correct,wrong,blank) VALUES ('i1','s1','Mol testi','[]',0,'Kimya',8,2,0)",
        f"INSERT INTO koc_gunluk (id,gun,tur,metin,kaynak,created_at,updated_at) VALUES ('g1','2026-12-22','gun','Gun notu','ogrenci_dedi',{s},{s})",
    ]:
        h = sql(q)
        if h:
            print('SQL HATASI', h, q[:90])
    sh(f'chown $(stat -c %u:%g {os.path.dirname(DB)}) {DB}*')
    ac()
    sonuc('Araçlar açılıyor', araclar())
    sonuc('yedek düğmesi', dokun('^Tüm veriyi dışa aktar', 10, kaydir=12))
    time.sleep(8)
    resim('yedek')
    # Paylaşım penceresi emülatörde dosyaya kaydedemiyor: uygulamanın hazırladığı ZIP'i İndirilenler'e koyarız.
    zipler = sh(f'find /data/data/{P}/cache -name "*.zip"').split()
    print('ZIP', zipler)
    sonuc('yedek ZIP hazır', len(zipler) > 0)
    if not zipler:
        resim('yedek-yok')
        sys.exit(1)
    sh(f'mkdir -p /sdcard/Download; cp "{zipler[-1]}" /sdcard/Download/yedek.zip; am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file:///sdcard/Download/yedek.zip')
    sh('input keyevent KEYCODE_BACK')

    # --- 2. yeni sürüm, geri yükleme
    kur(yeni)
    ac()
    d.hosgeldin()
    dokun('^Allow$|^İzin ver$', 10)
    kapat()
    sonuc('yeni kurulum şema 37', sql('PRAGMA user_version') == '37')
    ac()
    sonuc('Araçlar açılıyor', araclar())
    dokun('^Yedekten geri yükle', 10, kaydir=12)
    time.sleep(3)
    if not bul('yedek.zip', 5):
        dokun('Show roots', 5)
        dokun('^Downloads', 5)
    dokun('yedek.zip', 10)
    dokun('^Geri yükle$', 10)
    sonuc('geri yükleme hazır', bul('Geri yükleme hazır', 30) is not None)
    resim('geri-yukleme')
    dokun('^Kapat$', 5)
    kapat()
    ac()
    time.sleep(3)
    kapat()
    sonuc('geri yüklenen veri şema 37', sql('PRAGMA user_version') == '37', sql('PRAGMA user_version'))
    sonuc('eski kayıtlar duruyor', sql('SELECT (SELECT COUNT(*) FROM okulda_islenen)||(SELECT COUNT(*) FROM koc_cizelge WHERE id=\'c1\')||(SELECT COUNT(*) FROM takvim_kalemleri)||(SELECT COUNT(*) FROM study_sessions)') == '2141')

    # --- 3. çizelge
    sonuc('Günlük çizelge açılıyor', cizelge_ac())
    time.sleep(2)
    resim('cizelge')
    m = ' ~ '.join(t for t, _ in ekran())
    print('EKRAN', m)
    sirada = [m.find(x) for x in ['09:00', 'Fizik', 'Mol', 'Hucre', 'Eski blok', 'Aksam etudu', 'Mol testi', 'Gun notu']]
    sonuc('hepsi saat sırasıyla', -1 not in sirada and sirada == sorted(sirada), sirada)
    dokun('Ne işlediğinizi yaz')
    yaz('Optik')
    resim('ders-formu')
    dokun('^Kaydet$')
    sonuc('işlenen derse yazıldı', bul('Optik', 6) is not None and sql("SELECT konu||bas_dk FROM okulda_islenen WHERE ders='Fizik'") == 'Optik540')
    dokun('^Ekle$')
    time.sleep(1)
    alana_yaz(-1, 'Paragraf%s30%ssoru')
    resim('ekle-formu')
    dokun('^Kaydet$')
    sonuc('dışarıdaki çalışma eklendi', bul('Paragraf 30 soru', 6) is not None)
    dokun('Paragraf 30 soru')
    dokun('^Sil$')
    time.sleep(2)
    sonuc('silindi', sql("SELECT COUNT(*) FROM koc_cizelge WHERE aciklama LIKE 'Paragraf%'") == '0')

    # --- 4. koç, sahte Claude
    open('/tmp/sahte_cevap', 'w').write('Güzel, yarın devam ederiz.\n<kayit>\n{"a":"cizelge_yaz","baslangic":"2026-12-22T16:45","bitis":"2026-12-22T17:00","tur":"yol","aciklama":"Servisle donus","kaynak":"ogrenci_dedi","guven":2}\n{"a":"cizelge_duzelt","id":"c1","aciklama":"Eski blok duzeldi"}\n</kayit>')
    kapat()
    ac()
    dokun('^Koç / Sekme')
    time.sleep(4)
    resim('koc')
    print('KOÇ EKRANI', [t[:60] for t, _ in ekran()][:30])
    if bul('^Anladım$|^Tamam$|^Başla$', 3):
        dokun('^Anladım$|^Tamam$|^Başla$', 3)
    alana_yaz(-1, 'bugun%sne%syaptim')
    resim('koc-yazi')
    dokun('^Gönder', 8)
    time.sleep(12)
    resim('koc-cevap')
    istek = [json.loads(x)['govde'] for x in open('/tmp/sahte_api.log')] if os.path.exists('/tmp/sahte_api.log') else []
    hepsi = '\n'.join(json.dumps(x, ensure_ascii=False) for x in istek)
    i = hepsi.find('## Günlük çizelge')
    print('ISTEK SAYISI', len(istek), 'BÖLÜM', hepsi[i:i + 1100].replace('\\n', '\n') if i >= 0 else 'YOK')
    sonuc('istekte tek çizelge', i >= 0 and 'Optik' in hepsi[i:] and 'Gizli çizelge' not in hepsi)
    sonuc('koçun yazdığı ve düzelttiği kayıtlı', sql("SELECT (SELECT COUNT(*) FROM koc_cizelge WHERE tur='yol')||(SELECT aciklama FROM koc_cizelge WHERE id='c1')") == '1Eski blok duzeldi')
    cizelge_ac()
    sonuc('koçun yazdığı ekranda', bul('Servisle donus', 6, kaydir=2) is not None)
    resim('cizelge-son')
    c = sh(f'logcat -d -b crash | grep -c {P}').strip()
    sonuc('çökme yok', c in ('0', ''), c)
    print('HATALAR', d.hatalar)
    sys.exit(1 if d.hatalar else 0)


main(sys.argv[1], sys.argv[2])
