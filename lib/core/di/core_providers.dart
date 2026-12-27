import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../ledger/ledger_service.dart';
import '../media/media_storage.dart';
import '../media/photo_capture_service.dart';
import '../notifications/session_chronometer.dart';
import '../utils/id_generator.dart';

// Asenkron başlatılan altyapı main() içinde override edilir.
final appDatabaseProvider = Provider<AppDatabase>(
    (ref) => throw UnimplementedError('appDatabaseProvider main() içinde override edilmeli'));
final mediaStorageProvider = Provider<MediaStorage>(
    (ref) => throw UnimplementedError('mediaStorageProvider main() içinde override edilmeli'));
final sessionChronometerProvider = Provider<SessionChronometer>(
    (ref) => throw UnimplementedError('sessionChronometerProvider main() içinde override edilmeli'));

/// Değişiklik defteri (iki yönlü senkron, geri alma).
final ledgerServiceProvider = Provider<LedgerService>((ref) => LedgerService(ref.watch(appDatabaseProvider)));

final idGeneratorProvider = Provider<IdGenerator>((ref) => const UuidV7Generator());
final clockProvider = Provider<Clock>((ref) => DateTime.now);
final photoCaptureProvider = Provider<PhotoCaptureService>((ref) => PhotoCaptureService());

/// Bugünün tarihi. Uygulama gece açık kalırsa listeler dünde kalmasın diye öne her gelişte
/// yenilenir (`app.dart`); gün aynıysa kimseyi yeniden çizdirmez.
final bugunProvider = Provider<DateTime>((ref) {
  final t = ref.watch(clockProvider)();
  return DateTime(t.year, t.month, t.day);
});
