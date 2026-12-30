#!/usr/bin/env python3
"""Resmî Cromite APK'sının kimliğini, adını ve logosunu yerinde değiştirir. Kod (dex, .so) aynen kalır.
yama.py <cromite.apk> <kocum res klasörü> <çıktı.apk>"""
import io, re, struct, sys, zipfile, zlib
from PIL import Image
src, kres, out = sys.argv[1:4]
ESKI, YENI, KOD = 'org.cromite.cromite', 'com.kocum.kocum', 41

def havuz(b, off, f):
    """off'taki string havuzunu f(i, metin, bicimli) ile yeniden kurar -> (yeni havuz, eski boy)."""
    typ, hs, size, n, ns, flags, so, sto = struct.unpack_from('<HHIIIIII', b, off)
    assert typ == 1 and hs == 28
    utf8 = bool(flags & 0x100)
    offs = struct.unpack_from('<%dI' % n, b, off + 28)
    data = bytearray(); yeni = []; gor = {}; say = 0
    for i, o in enumerate(offs):
        if o in gor and i >= ns: yeni.append(gor[o]); continue
        p = q = off + so + o
        if utf8:
            def ln(p):
                x = b[p]
                return (((x & 0x7f) << 8) | b[p+1], p+2) if x & 0x80 else (x, p+1)
            _, p = ln(p); bl, p = ln(p); raw = b[p:p+bl]; son = p + bl + 1
            s = raw.decode('utf-8', 'surrogatepass')if b'\xed' not in raw else None
        else:
            c, = struct.unpack_from('<H', b, p); p += 2
            if c & 0x8000: c2, = struct.unpack_from('<H', b, p); p += 2; c = ((c & 0x7fff) << 16) | c2
            s = b[p:p+2*c].decode('utf-16le', 'surrogatepass'); son = p + 2*c + 2
        t = f(i, s, i < ns) if s is not None else None
        gor[o] = len(data); yeni.append(len(data))
        if t is None or t == s: data += b[q:son]; continue
        say += 1
        if utf8:
            e = t.encode('utf-8'); u = len(t.encode('utf-16le')) // 2
            L = lambda x: bytes([x]) if x < 128 else bytes([0x80 | x >> 8, x & 255])
            data += L(u) + L(len(e)) + e + b'\0'
        else:
            e = t.encode('utf-16le'); assert len(e) < 65000
            data += struct.pack('<H', len(e)//2) + e + b'\0\0'
    while len(data) % 4: data += b'\0'
    stil = b[off+sto:off+size] if ns else b''
    if ns: assert sto > so
    bas = 28 + 4*n + 4*ns
    p = struct.pack('<HHIIIIII', 1, 28, bas + len(data) + len(stil), n, ns, flags & ~1, bas, bas + len(data) if ns else 0)
    p += struct.pack('<%dI' % n, *yeni) + b[off+28+4*n:off+28+4*n+4*ns] + bytes(data) + stil
    return p, size, say

def axml(b, kod=None):
    kimlik = lambda i, s, st: s.replace(ESKI, YENI) if ESKI in s else ('Koçum' if s == 'Cromite' else s)
    p, eski, say = havuz(b, 8, kimlik)
    r = bytearray(b[:8] + p + b[8+eski:]); struct.pack_into('<I', r, 4, len(r))
    if kod:
        # <manifest android:versionCode>: ilk START_ELEMENT içindeki tam sayı 801003702
        yer = [m.start() for m in re.finditer(re.escape(struct.pack('<HBBI', 8, 0, 0x10, 801003702)), r)]
        assert len(yer) == 1, yer
        struct.pack_into('<I', r, yer[0] + 4, kod)
    return bytes(r), say

def arsc(b):
    def f(i, s, st):
        if st or 'Cromite' not in s: return s
        return re.sub(r'(?<![/\w.])Cromite(?![\w/])', 'Koçum', s)
    p, eski, say = havuz(b, 12, f)
    r = bytearray(b[:12] + p + b[12+eski:]); struct.pack_into('<I', r, 4, len(r))
    a = 12 + len(p); assert struct.unpack_from('<H', r, a)[0] == 0x200
    ad = bytes(r[a+12:a+12+256]).decode('utf-16le').rstrip('\0'); assert ad == ESKI, ad
    r[a+12:a+12+256] = YENI.encode('utf-16le').ljust(256, b'\0')
    return bytes(r), say

z = zipfile.ZipFile(src); degis = {}
m, n = axml(z.read('AndroidManifest.xml'), KOD); degis['AndroidManifest.xml'] = m; print('manifest metni', n)
for f in ('res/HU.xml', 'res/qG.xml'): degis[f], n = axml(z.read(f)); print(f, n)
degis['resources.arsc'], n = arsc(z.read('resources.arsc')); print('arayüz metni', n)
# Logo: r21 ön plan = mipmap/layered_app_icon, BJ ön plan = layered_app_icon_foreground, tek renk = 7f09069d
L = open('r.txt', encoding='utf-8', errors='replace').read()
def dosyalar(i): return sorted(set(re.findall(r'resource 0x%s org\.cromite\.cromite:\S+: t=\S+ d=\S+ \(.*?\)\n\s+\(string8\) "([^"]+)"' % i, L)))
def coz(b): return Image.open(io.BytesIO(b))
on = Image.open(kres + '/drawable-xxxhdpi/ic_launcher_foreground.png').convert('RGBA')
tam = Image.open(kres + '/mipmap-xxxhdpi/ic_launcher.png').convert('RGBA')
for i, kaynak in (('7f110001', on), ('7f110000', tam)):
    for f in dosyalar(i):
        if f.endswith('.xml'): print('atlandı', f); continue
        g = coz(z.read(f)); o = io.BytesIO(); kaynak.resize(g.size, Image.LANCZOS).save(o, 'PNG' if g.format == 'PNG' else 'WEBP', **({} if g.format == 'PNG' else {'lossless': True}))
        degis[f] = o.getvalue(); print('logo', i, f, g.format, g.size)
# Yuvarlak simge ve tek renk simge de aynı simgeyi göstersin: BJ yerine r21'in kendisi
r21 = z.read('res/r21.xml'); assert r21.count(struct.pack('<I', 0x7f09069d)) == 1
degis['res/r21.xml'] = degis['res/BJ.xml'] = r21.replace(struct.pack('<I', 0x7f09069d), struct.pack('<I', 0x7f110001))
print('tek renk', dosyalar('7f09069d'))

w = open(out, 'wb'); merkez = b''; raw = open(src, 'rb'); adet = 0
for i in z.infolist():
    if i.filename.startswith('META-INF/') : continue
    ad = i.filename.encode()
    if i.filename in degis:
        d = degis[i.filename]; crc = zlib.crc32(d); boy = len(d)
        if i.compress_type == 8: c = zlib.compressobj(9, 8, -15); d = c.compress(d) + c.flush()
    else:
        raw.seek(i.header_offset); h = raw.read(30); a, e = struct.unpack_from('<HH', h, 26); raw.seek(a + e, 1)
        d = raw.read(i.compress_size); crc, boy = i.CRC, i.file_size
    yer = w.tell(); hiza = (16384 if ad.endswith(b'.so') else 4) if i.compress_type == 0 else 1
    bosluk = -(yer + 30 + len(ad)) % hiza
    if 0 < bosluk < 6 : bosluk += hiza * (1 if hiza > 4 else 2)
    ek = struct.pack('<HHH', 0xd935, bosluk - 4, hiza) + bytes(bosluk - 6) if bosluk else b''
    ort = struct.pack('<HHHHHIII', 20, 0x800, i.compress_type, 0, 0x21, crc, len(d), boy)
    w.write(b'PK\3\4' + ort + struct.pack('<HH', len(ad), len(ek)) + ad + ek + d)
    merkez += b'PK\1\2' + struct.pack('<H', 20) + ort + struct.pack('<HHHHHII', len(ad), 0, 0, 0, 0, 0, yer) + ad; adet += 1
yer = w.tell(); w.write(merkez + b'PK\5\6' + struct.pack('<HHHHIIH', 0, 0, adet, adet, len(merkez), yer, 0)); w.close()
