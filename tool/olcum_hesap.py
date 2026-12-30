# Gecici: build/gun.json isteklerinin yaklasik tutari. Karakterden token TAHMINI, onbellek kurallari gercek.
import json, hashlib, sys, collections, datetime as dt
KAT = float(sys.argv[3]) if len(sys.argv) > 3 else 2.75  # harf/token, Turkce + JSON tahmini
F = {'haiku': (.10, .50, .01, .125, .20), 'sonnet': (2, 10, .10, 2.5, 4), 'opus': (4, 20, .2, 5, 8)}
DUSUNME = {'haiku': 0, 'sonnet': 170, 'opus': 170}
tok = lambda s: len(s) / KAT
def bloklar(j):
    r = [('t', json.dumps({k: v for k, v in t.items() if k != 'cache_control'}, ensure_ascii=False), t.get('cache_control'), 0) for t in j.get('tools', [])]
    s = j.get('system') or []
    r += [('s', b['text'], b.get('cache_control'), 0) for b in ([{'text': s}] if isinstance(s, str) else s)]
    for m in j['messages']:
        c = m['content']
        for b in ([{'type': 'text', 'text': c}] if isinstance(c, str) else c):
            foto = b.get('type') == 'image'
            y = b.get('text') if b.get('type') == 'text' else json.dumps({k: v for k, v in b.items() if k not in ('cache_control', 'source')}, ensure_ascii=False)
            r.append((m['role'], y + (hashlib.md5(json.dumps(b['source']).encode()).hexdigest() if foto else ''), b.get('cache_control'), 1500 if foto else 0))
    return r
def hesap(l):
    onb, top = {}, collections.Counter()
    gun = collections.defaultdict(collections.Counter)
    for i in l:
        j, t = i['istek'], dt.datetime.fromisoformat(i['zaman'])
        if t.day != 24 and len({x['zaman'][:10] for x in l}) > 1: say = False
        else: say = True
        m = next(k for k in F if k in j['model'])
        f = F[m]
        h, boy, dizi = hashlib.md5(m.encode()), 0, []
        for rol, y, cc, ek in bloklar(j):
            h.update((rol + y).encode()); boy += ek or tok(y)
            dizi.append((h.hexdigest(), boy, cc))
        son = max([n for n, d in enumerate(dizi) if d[2]], default=-1)
        vur = max([n for n in range(son + 1) if dizi[n][0] in onb and onb[dizi[n][0]][0] > t], default=-1)
        oku = dizi[vur][1] if vur >= 0 else 0
        mal = oku * f[2]; once = oku
        if vur >= 0: k = dizi[vur][0]; onb[k] = (t + onb[k][1], onb[k][1])
        for n in range(vur + 1, son + 1):
            if dizi[n][2]:
                saat = dizi[n][2].get('ttl') == '1h'
                mal += (dizi[n][1] - once) * (f[4] if saat else f[3]); once = dizi[n][1]
                om = dt.timedelta(minutes=60 if saat else 5); onb[dizi[n][0]] = (t + om, om)
        mal += (boy - once) * f[0]
        cik = tok(i['cikti']) + (DUSUNME[m] if j['max_tokens'] >= 4000 else 0)
        if j['max_tokens'] == 0: cik = 0
        mal += cik * f[1]
        if say:
            top['istek'] += 1; top['sent'] += mal / 1e4; top[m] += 1; top[m + '_sent'] += mal / 1e4
            print(f"  {i['zaman'][11:16]} {m:6} girdi {boy:6.0f} okunan {oku:6.0f} {mal/1e4:5.2f} sent  {i['ad']}")
    print('TOPLAM', sys.argv[2], {k: round(v, 2) for k, v in top.items()})
hesap(json.load(open(sys.argv[1])))
