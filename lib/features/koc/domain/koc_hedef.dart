/// Hedef ve hedef netler (öğrenci girer; koç yalnız okur ve önerir). Saf Dart.
/// `app_meta` `koc.hedef` anahtarında JSON olarak saklanır.
library;

import 'dart:convert';

const kocHedefAnahtari = 'koc.hedef';

class KocHedef {
  const KocHedef({this.hedef = '', this.tytNet, this.aytNet, this.yakinHedef = '', this.yakinTytNet, this.yakinAytNet});

  /// Örn. "İTÜ Elektrik Mühendisliği".
  final String hedef;
  final double? tytNet;
  final double? aytNet;

  /// Daha yakın, ara hedef (örn. "Mart denemesinde TYT 85").
  final String yakinHedef;
  final double? yakinTytNet;
  final double? yakinAytNet;

  bool get bos => hedef.isEmpty && tytNet == null && aytNet == null && yakinHedef.isEmpty && yakinTytNet == null && yakinAytNet == null;

  String toJson() => jsonEncode({
        'hedef': hedef,
        if (tytNet != null) 'tyt': tytNet,
        if (aytNet != null) 'ayt': aytNet,
        'yakin': yakinHedef,
        if (yakinTytNet != null) 'yakin_tyt': yakinTytNet,
        if (yakinAytNet != null) 'yakin_ayt': yakinAytNet,
      });

  static double? _net(Object? v) => v is num && v >= 0 && v <= 120 ? v.toDouble() : null;

  static KocHedef ayristir(String? s) {
    if (s == null || s.isEmpty) return const KocHedef();
    try {
      final j = jsonDecode(s);
      if (j is! Map) return const KocHedef();
      return KocHedef(
        hedef: j['hedef'] is String ? j['hedef'] as String : '',
        tytNet: _net(j['tyt']),
        aytNet: _net(j['ayt']),
        yakinHedef: j['yakin'] is String ? j['yakin'] as String : '',
        yakinTytNet: _net(j['yakin_tyt']),
        yakinAytNet: _net(j['yakin_ayt']),
      );
    } on FormatException {
      return const KocHedef();
    }
  }

  String ozet() {
    if (bos) return 'Hedef girilmemiş (Ayarlar > Hedef). Sorup öğren, uydurma.';
    String n(double? x) => x == null ? '?' : (x == x.roundToDouble() ? x.toInt().toString() : x.toStringAsFixed(1));
    return [
      if (hedef.isNotEmpty || tytNet != null || aytNet != null) '- Hedef: ${hedef.isEmpty ? '(adı yok)' : hedef}; TYT net ${n(tytNet)}, AYT net ${n(aytNet)}',
      if (yakinHedef.isNotEmpty || yakinTytNet != null || yakinAytNet != null)
        '- Yakın hedef: ${yakinHedef.isEmpty ? '(adı yok)' : yakinHedef}; TYT net ${n(yakinTytNet)}, AYT net ${n(yakinAytNet)}',
    ].join('\n');
  }
}
