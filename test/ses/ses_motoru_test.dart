import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/ses/ses_motoru.dart';

const _kanal = MethodChannel('kocum/ses');

void main() {
  late List<String> cagrilar;
  late List<SesOlayi> olaylar;
  var no = 0;

  TelefonSesi kur(WidgetTester t) {
    cagrilar = [];
    olaylar = [];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_kanal, (c) async {
      cagrilar.add(c.method);
      return c.method == 'dinle' ? ++no : null;
    });
    final m = TelefonSesi();
    final a = m.olaylar.listen(olaylar.add);
    addTearDown(a.cancel);
    return m;
  }

  Future<void> telefon(WidgetTester t, String ad, [Map<String, Object?> ek = const {}]) => t.binding.defaultBinaryMessenger
      .handlePlatformMessage('kocum/ses', const StandardMethodCodec().encodeMethodCall(MethodCall('olay', {'ad': ad, 'no': no, ...ek})), (_) {});

  testWidgets('hizmet hiç cevap vermezse mikrofon kapanır ve söylenir', (t) async {
    final m = kur(t);
    await m.dinle();
    await t.pump(const Duration(seconds: 14));
    expect(olaylar, isEmpty);
    await t.pump(const Duration(seconds: 2));
    expect((olaylar.single as SesHata).hata, SesHatasi.diger);
    expect(cagrilar, ['dinle', 'birak']);
  });

  testWidgets('duyulan söz kaybolmaz: hizmet susarsa son hâli gelir', (t) async {
    final m = kur(t);
    await m.dinle();
    await telefon(t, 'hazir');
    await t.pump(const Duration(seconds: 10));
    await telefon(t, 'kismi', {'metin': 'limit nasıl'});
    await t.pump(const Duration(seconds: 10));
    await telefon(t, 'kismi', {'metin': 'limit nasıl çalışılır'});
    await t.pump(const Duration(seconds: 16));
    expect((olaylar.last as SesSon).metin, 'limit nasıl çalışılır');
    // Bırakılan dinlemenin geç gelen sonucu ikinci kez yazılmaz.
    final n = olaylar.length;
    await telefon(t, 'son', {'metin': 'limit nasıl çalışılır'});
    expect(olaylar, hasLength(n));
  });

  testWidgets('olağan bitişte ve bırakınca süre işlemez', (t) async {
    final m = kur(t);
    await m.dinle();
    await telefon(t, 'son', {'metin': 'tamam'});
    await t.pump(const Duration(seconds: 20));
    expect(olaylar, hasLength(1));
    await m.dinle();
    await m.birak();
    await t.pump(const Duration(seconds: 20));
    expect(olaylar, hasLength(1));
  });
}
