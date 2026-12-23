import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/database/app_database.dart';
import 'package:kocum/core/ledger/ledger_service.dart';
import 'package:kocum/features/anlik/data/anlik_repository_impl.dart';
import 'package:kocum/features/koc/data/koc_arac_yurutucu.dart';
import 'package:kocum/features/koc/data/koc_araclari.dart';
import 'package:kocum/features/koc/data/koc_gizli_deposu.dart';
import 'package:kocum/features/koc/domain/coach_model.dart';
import 'package:kocum/features/library/data/library_data.dart';
import 'package:kocum/features/takvim/data/takvim_deposu.dart';
import 'package:kocum/features/yapilacaklar/data/yapilacak_deposu.dart';

final simdi = DateTime(2026, 12, 22, 21, 0);

/// Uydurma bir program (gerçek okul, öğretmen ya da saat değil).
Map<String, Object?> kalem(String baslik, List<int> gunler, String bas, String bit) =>
    {'tur': 'ders', 'baslik': baslik, 'gunler': gunler, 'baslangic': bas, 'bitis': bit, 'kaynak': 'fotograf'};

void main() {
  late AppDatabase d;
  late KocAracYurutucu y;
  late TakvimDeposu takvim;

  setUp(() async {
    d = AppDatabase(NativeDatabase.memory());
    takvim = TakvimDeposu(d, clock: () => simdi);
    y = KocAracYurutucu(
      db: d,
      araclar: KocAraclari(d, kanal: 'uygulama', clock: () => simdi),
      takvim: takvim,
      yapilacak: YapilacakDeposu(d, clock: () => simdi),
      kutuphane: DriftLibraryRepository(d),
      anlik: DriftAnlikRepository(d),
      gizli: KocGizliDeposu(d, clock: () => simdi),
      clock: () => simdi,
    );
  });
  tearDown(() => d.close());

  Future<KocAracCevabi> calistir(String ad, Map<String, Object?> g) => y.calistir(ad, g, oturum: 'koc:test');

  test('toplu ekleme tek çağrıda yazar, tek işlem satırı döner, defter oturumunda', () async {
    final c = await calistir('takvim_toplu_ekle', {
      'ogeler': [
        kalem('Fizik', [1, 3], '09:00', '09:40'),
        kalem('Kimya', [2], '10:00', '10:40'),
        kalem('Edebiyat', [4, 5], '11:00', '11:40'),
      ],
    });
    expect(c.hata, isFalse, reason: c.metin);
    expect(c.ozet, 'Takvime 3 kalem ekledim');
    final hepsi = await takvim.hepsi();
    expect(hepsi.map((k) => k.baslik).toSet(), {'Fizik', 'Kimya', 'Edebiyat'});
    expect(hepsi.every((k) => k.kaynak == 'foto'), isTrue);
    expect(await LedgerService(d).history(session: 'koc:test'), hasLength(greaterThanOrEqualTo(3)));
  });

  test('yeniden denenen tur aynı kalemleri ikinci kez yazmaz', () async {
    final g = {
      'ogeler': [kalem('Fizik', [1], '09:00', '09:40'), kalem('Kimya', [2], '10:00', '10:40')],
    };
    await calistir('takvim_toplu_ekle', g);
    final c = await calistir('takvim_toplu_ekle', {
      'ogeler': [...g['ogeler']! as List, kalem('Biyoloji', [3], '11:00', '11:40')],
    });
    expect(c.metin, 'Eklenen: 1, zaten vardı: 2.');
    expect(c.ozet, 'Takvime 1 kalem ekledim (2 kalem zaten vardı)');
    expect(await takvim.hepsi(), hasLength(3));
    final tek = await calistir('takvim_ekle', kalem('Fizik', [1], '09:00', '09:40'));
    expect(tek.ozet, isNull);
    expect(await takvim.hepsi(), hasLength(3));
  });

  test('bir kalem bozuksa HİÇBİRİ yazılmaz ve hata sırayı söyler', () async {
    final c = await calistir('takvim_toplu_ekle', {
      'ogeler': [kalem('Fizik', [1], '09:00', '09:40'), kalem('Kimya', [2], '25:00', '10:40')],
    });
    expect(c.hata, isTrue);
    expect(c.metin, contains('2. kalem'));
    expect(await takvim.hepsi(), isEmpty);
  });
}
