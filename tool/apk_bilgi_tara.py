"""APK'nın içinde sıkıntılı bilgi (gizli anahtar, şifre dosyası, kişisel bilgi) var mı diye bakar.

DEĞER YAZMAZ: bulduğunun yalnız türünü, dosyasını ve sayısını yazar (Actions günlükleri herkese açıktır).
E-postanın yalnız alan adı yazılır. Kelimeler kısa özet (SHA-256) olarak listelenir: kişisel adlar bu
dosyaya yazılmadan, günlük indirilip başka yerde karşılaştırılır. Karar vermez; sonucu insan okur.

Kullanım: python3 tool/apk_bilgi_tara.py uygulama.apk [depo_klasoru]
"""
import collections
import gzip
import hashlib
import io
import os
import re
import sys
import zipfile

GIZLI = {
    'Claude anahtarı': rb'sk-ant-[A-Za-z0-9_-]{16,}',
    'sk- anahtarı': rb'\bsk-(?!ant-)[A-Za-z0-9_-]{20,}',
    'GitHub': rb'\b(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})',
    'Google': rb'AIza[0-9A-Za-z_-]{35}',
    'AWS': rb'\b(?:AKIA|ASIA)[0-9A-Z]{16}\b',
    'Slack': rb'\bxox[abprs]-[0-9A-Za-z-]{10,}',
    'GitLab/HF': rb'\b(?:glpat-[0-9A-Za-z_-]{20,}|hf_[A-Za-z0-9]{30,})',
    'JWT': rb'\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}',
    'Özel anahtar gövdesi': rb'-----BEGIN [A-Z ]*PRIVATE KEY-----\s*[A-Za-z0-9+/=]{20,}',
    'Yazılı şifre': rb'(?i)\b(?:password|passwd|sifre|storePassword|keyPassword|api_?key|secret)\s*[=:]\s*["\'][^"\'\s]{6,}["\']',
    'Adreste kullanıcı:şifre': rb'https?://[^/\s:@"\']{2,}:[^/\s:@"\']{3,}@',
}
KISISEL = {
    'Telefon': rb'(?<![\d.])(?:\+90[ -]?|0)5\d{2}[ -]?\d{3}[ -]?\d{2}[ -]?\d{2}(?![\d.])',
    'IBAN': rb'\bTR\d{24}\b',
}
EPOSTA = re.compile(rb'[A-Za-z0-9._%+-]{1,40}@([A-Za-z0-9-]{2,}(?:\.[A-Za-z0-9-]{2,})*\.[a-z]{2,6})\b')
IP = re.compile(rb'(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?![\d.])')
YOL = re.compile(rb'(?:/home/|/Users/|[A-Z]:\\Users\\)([A-Za-z0-9._-]{2,})')
HOST = re.compile(rb'https?://([A-Za-z0-9.-]{4,})')
UZUN = re.compile(rb'[A-Za-z0-9+/_-]{32,}={0,2}')
KELIME = re.compile(r'[a-z]{3,}')
UZANTI = re.compile(r'(?i)\.(jks|keystore|p12|pfx|pem|key|env|db|sqlite3?|zip|bak|csv|xlsx?|docx?|pdf|jpe?g|heic|mp[34]|m4a)$|key\.properties')
TR = str.maketrans('ıİşŞğĞüÜöÖçÇâÂîÎûÛ', 'iissgguuooccaaiiuu')


def ozet(m):
    return hashlib.sha256(m.encode() if isinstance(m, str) else m).hexdigest()


def genisler(veri):
    """UTF-16LE yazılmış dizgiler (Dart, Türkçe harfli dizgileri böyle saklar)."""
    for kay in (0, 1):
        yield re.sub(r'[^\x20-\x7eçğıöşüÇĞİÖŞÜâîûÂÎÛ]+', '\n', veri[kay:].decode('utf-16-le', 'replace'))


def dosyalar(ad, veri, derinlik=0):
    yield ad, veri
    if derinlik < 4 and veri[:4] == b'PK\x03\x04':
        with zipfile.ZipFile(io.BytesIO(veri)) as z:
            for b in z.infolist():
                if not b.is_dir():
                    yield from dosyalar(f'{ad}!{b.filename}' if ad else b.filename, z.read(b), derinlik + 1)
    elif derinlik < 4 and veri[:2] == b'\x1f\x8b':
        yield from dosyalar(f'{ad}!gz', gzip.decompress(veri), derinlik + 1)


def main(yol, depo):
    with open(yol, 'rb') as f:
        apk = f.read()
    print(f'APK {len(apk)} bayt, sha256 {ozet(apk)}')
    say, ayrinti = collections.Counter(), collections.defaultdict(collections.Counter)
    kelimeler, uzunlar = set(), set()
    for ad, veri in dosyalar('', apk):
        if not ad:
            continue  # sıkıştırılmış APK'nın kendisi; içi aşağıda açılmış olarak taranır
        say['dosya'] += 1
        say['bayt'] += len(veri)
        genis = '\n'.join(genisler(veri))
        metin = veri + b'\n' + genis.encode()
        for tur, d in {**GIZLI, **KISISEL}.items():
            n = len(re.findall(d, metin))
            if n:
                ayrinti['BULGU'][f'{tur} · {ad}'] += n
        if UZANTI.search(ad):
            ayrinti['ŞÜPHELİ UZANTI'][ad] += 1
        if veri[:15] == b'SQLite format 3':
            ayrinti['VERİTABANI DOSYASI'][ad] += 1
        if b'Exif\x00\x00' in veri[:4096] or (veri[:4] == b'\x89PNG' and re.search(rb'(tEXt|iTXt|eXIf)', veri)):
            ayrinti['RESİM ÜST BİLGİSİ'][ad] += 1
        kok = ad.rsplit('/', 1)[-1] if ad.startswith('lib/') else ad
        for m in EPOSTA.finditer(metin):
            ayrinti['E-POSTA ALAN ADI'][f'{m[1].decode()} · {kok}'] += 1
        for m in IP.finditer(metin):
            if not ad.endswith('.so') or kok == 'libapp.so':
                ayrinti['IP'][f'{m[0].decode()} · {kok}'] += 1
        for m in YOL.finditer(metin):
            kim = m[1].decode()
            ayrinti['EV KLASÖRÜ'][f"{kim if kim in ('runner', 'home') else 'özet ' + ozet(kim)[:10]} · {kok}"] += 1
        for m in HOST.finditer(metin):
            ayrinti['ADRES'][f'{m[1].decode()} · {kok}'] += 1
        if ad.startswith('assets/flutter_assets/assets/') and depo:
            kaynak = os.path.join(depo, ad[len('assets/flutter_assets/'):])
            ayni = os.path.isfile(kaynak) and open(kaynak, 'rb').read() == veri
            ayrinti['VARLIK DEPODAKİYLE AYNI' if ayni else 'VARLIK FARKLI'][ad] += 1
        if kok == 'libapp.so':
            uzunlar |= {m for m in UZUN.findall(veri) if re.search(rb'\d', m) and re.search(rb'[A-Za-z]', m)}
        duz = (veri.decode('latin-1') + '\n' + veri.decode('utf-8', 'ignore') + '\n' + genis).translate(TR).lower()
        kelimeler |= set(KELIME.findall(duz)) if not ad.endswith(('.ttf', '.otf', '.png', '.webp')) else set()
    print(f"Taranan: {say['dosya']} dosya, {say['bayt']} bayt (açılmış).")
    for bolum, c in ayrinti.items():
        print(f'== {bolum} ({len(c)})')
        for k, n in sorted(c.items())[:400]:
            print(f'   {k} x{n}')
    if not ayrinti['BULGU']:
        print('Gizli anahtar, şifre, telefon ya da IBAN biçiminde bir şey bulunmadı.')
    print(f'== UZUN DİZGİ BİÇİMLERİ ({len(uzunlar)}) harf a, rakam 9; değer yazılmaz')
    for m in sorted(uzunlar):
        t = m.decode()
        tur = 'onaltılık' if re.fullmatch(r'[0-9a-fA-F]+', t) else 'karışık'
        print(f"   {ozet(m)[:10]} {len(t)} {tur} {re.sub('[0-9]', '9', re.sub('[A-Za-z]', 'a', t))[:90]}")
    for etiket, kume in (('UZUN', uzunlar), ('KELIME', kelimeler)):
        o = sorted(ozet(k)[:10] for k in kume)
        print(f'== {etiket} OZETLERI {len(o)}')
        for i in range(0, len(o), 40):
            print(f'{etiket}# ' + ' '.join(o[i:i + 40]))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None))
