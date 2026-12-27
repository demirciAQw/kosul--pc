import 'dart:convert';

import 'package:flutter/services.dart';

import 'domain/alarm.dart';

/// Telefonun bildirim ve alarm ayarlarının durumu ("neden gelmiyor" sorusunun cevabı).
class BildirimSagligi {
  const BildirimSagligi({
    this.bildirim = true,
    this.kapaliKanallar = const [],
    this.tamZaman = true,
    this.pilSerbest = true,
    this.arkaPlanKisitli = false,
    this.tamEkran = true,
    this.rahatsizEtme = false,
    this.flasVar = true,
    this.zilModu = 2,
    this.alarmSesi = 1,
    this.uretici = '',
    this.susBitis,
    this.kayit = const [],
  });
  final bool bildirim;
  final List<String> kapaliKanallar;
  final bool tamZaman;
  final bool pilSerbest;
  final bool arkaPlanKisitli;
  final bool tamEkran;
  final bool rahatsizEtme;

  /// Telefonun kamera flaşı var mı.
  final bool flasVar;

  /// 0 sessiz, 1 titreşim, 2 normal.
  final int zilModu;
  final int alarmSesi;
  final String uretici;
  final DateTime? susBitis;

  /// Son alarm olayları, yeniden eskiye.
  final List<({DateTime zaman, String baslik, String ne})> kayit;

  static BildirimSagligi coz(Map<Object?, Object?> m) {
    bool b(String k, bool yok) => m[k] is bool ? m[k]! as bool : yok;
    int i(String k, int yok) => m[k] is num ? (m[k]! as num).toInt() : yok;
    final sus = i('sus', 0);
    var kayit = const <({DateTime zaman, String baslik, String ne})>[];
    try {
      final j = jsonDecode(m['kayit'] as String? ?? '[]');
      kayit = [
        if (j is List)
          for (final x in j.whereType<Map<String, dynamic>>())
            (zaman: DateTime.fromMillisecondsSinceEpoch((x['zaman'] as num).toInt()), baslik: '${x['baslik']}', ne: '${x['ne']}'),
      ];
    } catch (_) {}
    return BildirimSagligi(
      bildirim: b('bildirim', true),
      kapaliKanallar: [if (m['kapaliKanallar'] is List) ...(m['kapaliKanallar']! as List).whereType<String>()],
      tamZaman: b('tamZaman', true),
      pilSerbest: b('pil', true),
      arkaPlanKisitli: b('arkaPlanKisitli', false),
      tamEkran: b('tamEkran', true),
      rahatsizEtme: b('rahatsizEtme', false),
      flasVar: b('flas', true),
      zilModu: i('zilModu', 2),
      alarmSesi: i('alarmSesi', 1),
      uretici: m['uretici'] as String? ?? '',
      susBitis: sus > DateTime.now().millisecondsSinceEpoch ? DateTime.fromMillisecondsSinceEpoch(sus) : null,
      kayit: kayit,
    );
  }
}

/// Bir ayar satırı: ne, neden önemli, düzeltmek için açılacak sayfa.
class SaglikMaddesi {
  const SaglikMaddesi(this.tur, this.baslik, this.aciklama, {this.onemli = false});

  /// `ayarAc` türü: bildirim, tamZaman, pil, tamEkran, ses, uygulama.
  final String tur;
  final String baslik;
  final String aciklama;

  /// Düzeltilmezse hiç gelmez (öbürleri yalnız geciktirir ya da kısar).
  final bool onemli;
}

/// Pil tasarrufu sert olan üreticilerde uygulamanın elle serbest bırakılacağı yer.
String? ureticiNotu(String uretici) => switch (uretici.toLowerCase()) {
      'xiaomi' || 'redmi' || 'poco' => 'Xiaomi, Redmi, POCO: Uygulama bilgisi > "Otomatik başlatma"yı aç, Pil tasarrufu > "Kısıtlama yok".',
      'huawei' || 'honor' => 'Huawei, Honor: Ayarlar > Pil > Uygulama başlatma > Koçum > elle yönet, üç seçeneği de aç.',
      'samsung' => 'Samsung: Uygulama bilgisi > Pil > "Kısıtlanmamış". Ayarlar > Pil > "Hiç uykuya geçmeyen uygulamalar"a Koçum\'u ekle.',
      'oppo' || 'realme' || 'oneplus' => 'Oppo, Realme, OnePlus: Uygulama bilgisi > Pil kullanımı > arka planda çalışmaya ve otomatik başlatmaya izin ver.',
      'vivo' || 'iqoo' => 'Vivo: Uygulama bilgisi > Pil > "Yüksek arka plan güç tüketimi"ne izin ver, otomatik başlatmayı aç.',
      _ => null,
    };

/// Telefonda düzeltilmesi gerekenler, önem sırasıyla. Boşsa her şey açık.
List<SaglikMaddesi> saglikMaddeleri(BildirimSagligi s, {bool alarmVar = false}) => [
      if (!s.bildirim) const SaglikMaddesi('bildirim', 'Bildirimler kapalı', 'Koçum için bildirim izni verilmemiş; hiçbir hatırlatma ve alarm gelmez.', onemli: true),
      if (s.bildirim && s.kapaliKanallar.isNotEmpty)
        SaglikMaddesi('bildirim', 'Kapalı bildirim türü var', 'Kapalı: ${s.kapaliKanallar.join(', ')}. Bildirim ayarlarından aç.', onemli: true),
      if (s.arkaPlanKisitli) const SaglikMaddesi('uygulama', 'Arka plan kısıtlı', 'Uygulama kapalıyken bildirim kurulamaz. Uygulama bilgisi > Pil > "Kısıtlanmamış" seç.', onemli: true),
      if (!s.tamZaman) const SaglikMaddesi('tamZaman', 'Tam zamanlı alarm izni yok', 'Hatırlatmalar geç gelir, alarm çalmayabilir.', onemli: true),
      if (!s.pilSerbest) const SaglikMaddesi('pil', 'Pil tasarrufu açık', 'Telefon uygulamayı uyutup bildirimi geciktirebilir. Listeden Koçum\'u bul, "Optimize etme"yi seç.'),
      if (alarmVar && !s.tamEkran) const SaglikMaddesi('tamEkran', 'Kilit ekranında alarm sayfası kapalı', 'Alarm yine çalar ama kapatmak için bildirime basman gerekir.'),
      if (alarmVar && s.alarmSesi == 0) const SaglikMaddesi('ses', 'Alarm sesi sıfırda', 'Telefonun alarm ses düzeyini yükselt.'),
    ];

/// Telefonun yerel alarm kanalı (tool/alarm_patch.dart). Android dışında ve kanal yokken sessizce
/// geçer.
class AlarmServisi {
  const AlarmServisi();
  static const _ch = MethodChannel('kocum/alarm');

  Future<T?> _cagir<T>(String ad, [Map<String, Object?>? arg]) async {
    try {
      return await _ch.invokeMethod<T>(ad, arg);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Map<String, Object?> _calis(AlarmCalisi c) => {
        'id': c.alarmId,
        'zaman': c.zaman.millisecondsSinceEpoch,
        'bas': c.bas?.millisecondsSinceEpoch ?? 0,
        'baslik': c.baslik,
        'metin': c.metin,
        'ses': c.ses,
        'tur': c.tur.anahtar,
        'sure': c.sureSn,
      };

  static String _ayar(AlarmAyarlari a) => jsonEncode({'sure': a.sureSn, 'titresim': a.titresim, 'flas': a.flas, 'sessizde': a.sessizdeCal});

  Future<int> kur(List<AlarmCalisi> calislar, AlarmAyarlari a) async =>
      await _cagir<int>('kur', {'liste': jsonEncode([for (final c in calislar.take(200)) _calis(c)]), 'ayar': _ayar(a)}) ?? 0;

  /// Hemen çalar (ayarları denemek için).
  Future<void> dene(AlarmCalisi c, AlarmAyarlari a) => _cagir<void>('dene', {'alarm': jsonEncode(_calis(c)), 'ayar': _ayar(a)});
  Future<void> durdur() => _cagir<void>('durdur');

  /// Oturum sürerken çalışma alarmı çalmaz.
  Future<void> oturum(DateTime? bas) => _cagir<void>('oturum', {'bas': bas?.millisecondsSinceEpoch ?? 0});
  Future<void> bugunSus(bool sus) => _cagir<void>('sus', {'bugun': sus});
  Future<BildirimSagligi?> durum() async {
    final m = await _cagir<Map<Object?, Object?>>('durum');
    return m == null ? null : BildirimSagligi.coz(m);
  }

  /// Telefon bu dosyayı çalabiliyor mu (kanal yoksa true: denetlenemedi).
  Future<bool> sesUygun(String yol) async => await _cagir<bool>('sesUygun', {'yol': yol}) ?? true;

  Future<bool> ayarAc(String tur) async => await _cagir<bool>('ayarAc', {'tur': tur}) ?? false;
}
