#!/usr/bin/env python3
"""Koçum'un alarm sesleri. Hepsi burada üretilir; dışarıdan ses kaydı KULLANILMAZ.

  tonlar : saf hesap (numpy), bu depoya ait
  robot_*: espeak-ng (GPLv3 program; çıktısı programın lisansına bağlı değildir) ile
           okunan kendi cümlelerimiz. Program ve ses verisi uygulamaya GİRMEZ.

  python3 tool/ses_uret.py <espeakng_loader klasörü>   (pip download espeakng-loader)
"""
import ctypes, pathlib, subprocess, sys, tempfile, wave
import numpy as np

SR = 22050
CIKIS = pathlib.Path(__file__).parent / 'android_ses' / 'res' / 'raw'


def zarf(n, a=0.005, r=0.05):
    e = np.ones(n)
    i, j = int(a * SR), int(r * SR)
    e[:i] = np.linspace(0, 1, i)
    e[-j:] = np.linspace(1, 0, j)
    return e


def t(s):
    return np.arange(int(s * SR)) / SR


def sus(s):
    return np.zeros(int(s * SR))


def dijital():
    b = np.sign(np.sin(2 * np.pi * 1760 * t(.09))) * .35 * zarf(int(.09 * SR), r=.01)
    return np.concatenate([np.concatenate([b, sus(.07)]) for _ in range(4)] + [sus(.45)])


def zil():
    x = t(1.6)
    s = sum(g * np.sin(2 * np.pi * f * x) * np.exp(-x * d) for f, g, d in
            [(880, .5, 3), (1318.5, .3, 4), (1760, .2, 5), (2637, .12, 7)])
    return np.concatenate([s, sus(.2)])


def gong():
    x = t(2.6)
    return sum(g * np.sin(2 * np.pi * f * x + .3 * np.sin(2 * np.pi * 3 * x)) * np.exp(-x * d) for f, g, d in
               [(147, .5, 1.1), (220, .3, 1.4), (311, .25, 1.8), (466, .15, 2.4), (698, .1, 3)])


def duduk():
    def uf(s):
        x = t(s)
        f = 2350 + 120 * np.sign(np.sin(2 * np.pi * 34 * x))
        g = np.random.default_rng(1).normal(0, .05, len(x))
        return (np.sin(2 * np.pi * np.cumsum(f) / SR) * .6 + g) * zarf(len(x), .02, .04)
    return np.concatenate([uf(.22), sus(.09), uf(.22), sus(.09), uf(.75), sus(.6)])


def yukselen():
    p = []
    for i, f in enumerate([523.25, 659.25, 784, 1046.5]):
        x = t(.28)
        p.append((np.sin(2 * np.pi * f * x) + .3 * np.sin(4 * np.pi * f * x)) * (.3 + .12 * i) * zarf(len(x), .01, .12))
    return np.concatenate(p + [sus(.5)])


CUMLELER = {
    'robot_otur': 'Otur, çalış!',
    'robot_tembel': 'Tembel! Kalk, çalış!',
    'robot_besdk': 'Beş dakika sonra çalışma başlıyor. Hazırlan!',
    'robot_telefon': 'Telefonu bırak, masaya geç!',
}


def robot(klasor):
    k = pathlib.Path(klasor)
    lib = ctypes.CDLL(str(next(k.glob('libespeak-ng.so*'))))
    lib.espeak_Initialize.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_char_p, ctypes.c_int]
    sr = lib.espeak_Initialize(2, 0, str(k / 'espeak-ng-data').encode(), 0)
    parca = []
    CB = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.POINTER(ctypes.c_short), ctypes.c_int, ctypes.c_void_p)

    @CB
    def cb(w, n, _):
        if w and n > 0:
            parca.append(np.ctypeslib.as_array(w, (n,)).copy())
        return 0
    lib.espeak_SetSynthCallback(cb)
    assert lib.espeak_SetVoiceByName(b'tr') == 0
    lib.espeak_SetParameter(1, 150, 0)   # hiz
    lib.espeak_SetParameter(3, 42, 0)    # perde
    out = {}
    for ad, c in CUMLELER.items():
        parca.clear()
        b = c.encode() + b'\0'
        assert lib.espeak_Synth(b, len(b), 0, 0, 0, 1, None, None) == 0
        lib.espeak_Synchronize()
        out[ad] = (np.concatenate(parca).astype(float) / 32768, sr)
    return out


def yaz(ad, x, sr=SR):
    x = x / max(1e-9, np.abs(x).max()) * .89
    with tempfile.NamedTemporaryFile(suffix='.wav') as f:
        with wave.open(f.name, 'wb') as w:
            w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
            w.writeframes((x * 32767).astype('<i2').tobytes())
        subprocess.run(['ffmpeg', '-y', '-loglevel', 'error', '-i', f.name, '-c:a', 'libvorbis', '-q:a', '2',
                        '-map_metadata', '-1', str(CIKIS / f'kocum_{ad}.ogg')], check=True)


if __name__ == '__main__':
    CIKIS.mkdir(parents=True, exist_ok=True)
    for ad, f in {'dijital': dijital, 'zil': zil, 'gong': gong, 'duduk': duduk, 'yukselen': yukselen}.items():
        yaz(ad, f())
    if len(sys.argv) > 1:
        for ad, (x, sr) in robot(sys.argv[1]).items():
            yaz(ad, np.concatenate([x, np.zeros(int(.5 * sr))]), sr)
