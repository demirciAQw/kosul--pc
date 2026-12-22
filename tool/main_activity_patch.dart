/// MainActivity tabanı: `configureFlutterEngine` geçersiz kılınır ki yerel
/// kanallar (güvenli depo, ekran süresi) tek satırla kaydolabilsin.
///
/// `flutter create` boş bir `class MainActivity : FlutterActivity()` üretir;
/// eskiden bu tabanı GenAI yaması yazıyordu (v10'da kaldırıldı). Saf ve
/// idempotent; test/main_activity_patch_test.dart ile denenir.
library;

const mainActivityMarker = 'Koçum: yerel kanalların kaydı';

/// MainActivity.kt kaynağından paket adı.
String? packageOf(String mainActivity) => RegExp(r'^package\s+([\w.]+)', multiLine: true)
    .firstMatch(mainActivity)
    ?.group(1);

/// Kanal kaydına hazır MainActivity. Zaten `configureFlutterEngine` varsa dokunmaz.
String patchMainActivityBase(String source) {
  if (source.contains('super.configureFlutterEngine(flutterEngine)')) return source;
  final pkg = packageOf(source);
  if (pkg == null) return source;
  return '''
package $pkg

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/// $mainActivityMarker (tool/main_activity_patch.dart).
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
    }
}
''';
}
