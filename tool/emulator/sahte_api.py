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
        olaylar = [
            {'type': 'message_start', 'message': {'model': 'sahte', 'usage': {'input_tokens': 1000, 'output_tokens': 1}}},
            {'type': 'content_block_start', 'index': 0, 'content_block': {'type': 'text', 'text': ''}},
            {'type': 'content_block_delta', 'index': 0, 'delta': {'type': 'text_delta', 'text': open('/tmp/sahte_cevap').read() if os.path.exists('/tmp/sahte_cevap') else f'Sahte koç mesajı {S.n}'}},
            {'type': 'content_block_stop', 'index': 0},
            {'type': 'message_delta', 'delta': {'stop_reason': 'end_turn'}, 'usage': {'output_tokens': 40}},
            {'type': 'message_stop'},
        ]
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
