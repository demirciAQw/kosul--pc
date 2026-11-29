import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/app_version.dart';
import 'package:kocum/core/database/app_database.dart';

void main() {
  test('kocumAppVersion pubspec.yaml sürümüyle aynı (derleme numarasız)', () {
    final line = File('pubspec.yaml').readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
    final version = line.substring('version:'.length).trim().split('+').first;
    expect(kocumAppVersion, version);
    expect(RegExp(r'^\d+\.\d+\.\d+$').hasMatch(kocumAppVersion), isTrue);
  });

  test('AppDatabase.currentSchemaVersion örnek şemasıyla aynı', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    expect(db.schemaVersion, AppDatabase.currentSchemaVersion);
  });
}
