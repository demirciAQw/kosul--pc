#!/usr/bin/env python3
"""Yalnız emülatör denemesi için: koçu sahte bir sunucuya bağlar (gerçek Claude çağrısı ve anahtar YOK).

  python3 tool/emulator/sahte_api.py yama     # derlemeden önce, yalnız CI'daki çalışma kopyasında
  python3 tool/emulator/sahte_api.py sunucu   # deneme sırasında

`yama` depoya işlenmez ve yayın derlemesinde çalışmaz: uygulama yalnız api.anthropic.com'a bağlanır.
"""
import http.server, json, os, sys, time

GUNLUK = '/tmp/sahte_api.log'


def yama():
    def degis(yol, eski, yeni):
        s = open(yol).read()
        assert eski in s, (yol, eski)
        open(yol, 'w').write(s.replace(eski, yeni, 1))
    p = 'lib/features/claude_api/data/claude_client.dart'
    degis(p, "if (request.url.scheme != 'https' || request.url.host != 'api.anthropic.com') {", "if (request.url.host != '10.0.2.2') {")
    p = 'lib/features/claude_api/domain/claude_request.dart'
    degis(p, 'https://api.anthropic.com', 'http://10.0.2.2:8089')
    # Anahtar gerçek depoya (Keystore) yazılır; ekransız motor onu oradan okur.
    degis('lib/main.dart', '  await dbReady;\n', "  await dbReady;\n  await AndroidApiKeyStore().save(const ApiKey('sk-ant-api03-SAHTE-EMULATOR-ANAHTARI-0000'));\n")
    degis('lib/main.dart', "import 'app/app.dart';", "import 'app/app.dart';\nimport 'features/claude_api/data/api_key_store.dart';\nimport 'features/claude_api/domain/claude_request.dart';")


def olay(bloklar, dur='end_turn', arama=0, cikti=40):
    o = [{'type': 'message_start', 'message': {'model': 'sahte', 'usage': {'input_tokens': 1000, 'output_tokens': 1}}}]
    for i, b in enumerate(bloklar):
        t = b['type']
        o.append({'type': 'content_block_start', 'index': i, 'content_block': {'type': 'text', 'text': ''} if t == 'text' else {**b, 'input': {}} if 'input' in b else b})
        if t == 'text':
            o.append({'type': 'content_block_delta', 'index': i, 'delta': {'type': 'text_delta', 'text': b['text']}})
            for c in b.get('citations', []):
                o.append({'type': 'content_block_delta', 'index': i, 'delta': {'type': 'citations_delta', 'citation': c}})
        if 'input' in b:
            o.append({'type': 'content_block_delta', 'index': i, 'delta': {'type': 'input_json_delta', 'partial_json': json.dumps(b['input'])}})
        o.append({'type': 'content_block_stop', 'index': i})
    u = {'output_tokens': cikti, **({'server_tool_use': {'web_search_requests': arama}} if arama else {})}
    return o + [{'type': 'message_delta', 'delta': {'stop_reason': dur}, 'usage': u}, {'type': 'message_stop'}]


def cevap(j, n):
    """Koç: web sorusu -> arama -> kayıtlı cevap. Öbür istekler kısa düz cevap."""
    araclar = json.dumps(j.get('tools', []))
    son = [m for m in j['messages'] if m['role'] == 'user'][-1]['content']
    son = son if isinstance(son, str) else json.dumps(son, ensure_ascii=False)
    if 'general-purpose' in json.dumps(j.get('system', '')):
        if 'pahali' in son:
            return olay([{'type': 'text', 'text': 'Uzun cevap.'}], cikti=22000)
        return olay([{'type': 'text', 'text': '**Roma**, efsaneye gore MO 753 yilinda kuruldu.\n\n1. Krallik\n2. Cumhuriyet\n3. Imparatorluk\n<kayit>\n{"a":"bilgi_yaz","bilgiler":[{"tur":"diger","konu":"Tarih","alan":"ilgi","deger":"Roma tarihini seviyor","kaynak":"ogrenci_dedi"}]}\n{"a":"yapilacak_ekle","baslik":"YASAK","tur":"gorev"}\n</kayit>'}])
    if 'web_search_2025' in araclar:
        return olay([
            {'type': 'server_tool_use', 'id': 'srvtoolu_1', 'name': 'web_search', 'input': {'query': 'yks'}},
            {'type': 'web_search_tool_result', 'tool_use_id': 'srvtoolu_1', 'content': [{'type': 'web_search_result', 'url': 'https://www.osym.gov.tr/', 'title': 't', 'encrypted_content': 'x'}]},
            {'type': 'text', 'text': 'Basvurular 6 Subat 2099 gunu basliyor.', 'citations': [{'type': 'web_search_result_location', 'url': 'https://www.osym.gov.tr/', 'title': 't', 'encrypted_index': 'e', 'cited_text': 'c'}]},
        ], arama=1)
    if '"tool_result"' in son:
        return olay([{'type': 'text', 'text': 'Basvuru 6 Subatta. Onaylarsan ekliyorum.\n<kayit>\n{"a":"yapilacak_ekle","baslik":"YKS basvurusu","tur":"gorev","son_tarih":"2099-02-06"}\n{"a":"alarm_kur","zaman":"2099-02-06T09:00","metin":"Basvur","istendi":true}\n</kayit>'}])
    if 'basvuru' in son and '"web_ara"' in araclar:
        return olay([{'type': 'tool_use', 'id': 'toolu_1', 'name': 'web_ara', 'input': {'soru': 'YKS basvurulari ne zaman?'}}], 'tool_use')
    return olay([{'type': 'text', 'text': f'Sahte cevap {n}'}])


class S(http.server.BaseHTTPRequestHandler):
    n = 0

    def log_message(self, *a):
        pass

    def do_POST(self):
        govde = self.rfile.read(int(self.headers.get('content-length', 0)))
        S.n += 1
        with open(GUNLUK, 'a') as f:
            f.write(json.dumps({'n': S.n, 't': time.time(), 'harf': len(govde), 'anahtar': self.headers.get('x-api-key', '')[-4:], 'govde': json.loads(govde)}, ensure_ascii=False) + '\n')
        time.sleep(float(open('/tmp/sahte_bekle').read()) if os.path.exists('/tmp/sahte_bekle') else 1)
        olaylar = cevap(json.loads(govde), S.n)
        veri = ''.join(f"event: {o['type']}\ndata: {json.dumps(o)}\n\n" for o in olaylar).encode()
        self.send_response(200)
        self.send_header('content-type', 'text/event-stream')
        self.send_header('content-length', str(len(veri)))
        self.end_headers()
        try:
            self.wfile.write(veri)
        except OSError:
            pass


if __name__ == '__main__':
    if sys.argv[1] == 'yama':
        yama()
    else:
        http.server.ThreadingHTTPServer(('0.0.0.0', 8089), S).serve_forever()
