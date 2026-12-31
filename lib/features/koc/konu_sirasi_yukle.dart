import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'domain/konu_sirasi.dart';

const _dersler = ['Matematik', 'Fizik', 'Kimya', 'Biyoloji', 'Edebiyat'];

/// Uygulamadaki MEB 11. sınıf şablonlarından konu sırası. Okunamayan ders atlanır.
Future<List<DersSirasi>> mebDersSiralari() async {
  final out = <DersSirasi>[];
  for (final d in _dersler) {
    try {
      out.add(sablondanSira(jsonDecode(await rootBundle.loadString('assets/templates/MEB_11_$d.json')) as Map<String, dynamic>));
    } catch (_) {}
  }
  return out;
}
