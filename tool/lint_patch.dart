/// APK derlemesi: release derlemede Android lint'in "lintVital" adımı kapatılır.
/// 2026-11-19'dan beri CI'da `:camera_android_camerax:lintVitalAnalyzeRelease`
/// lint'in kendi hatasıyla (NoSuchMethodError, JavaDocParser) düşüyor; testler
/// geçse de APK çıkmıyordu. Lint uygulamanın davranışını değiştirmez, yalnızca
/// uyarı tarar; `flutter analyze` ve testler yine derlemeyi kapılar.
/// Saf ve idempotent.
library;

const lintMarker = 'kocum-lint';

const _kts = '\n'
    '// $lintMarker: release derlemede lintVital kapalı (eklenti lint hatası APK\'yı düşürüyordu).\n'
    'android {\n'
    '    lint {\n'
    '        checkReleaseBuilds = false\n'
    '        abortOnError = false\n'
    '    }\n'
    '}\n';

const _groovy = '\n'
    '// $lintMarker: release derlemede lintVital kapalı (eklenti lint hatası APK\'yı düşürüyordu).\n'
    'android {\n'
    '    lint {\n'
    '        checkReleaseBuilds false\n'
    '        abortOnError false\n'
    '    }\n'
    '}\n';

String patchLintKts(String gradle) =>
    gradle.contains(lintMarker) ? gradle : '$gradle$_kts';

String patchLintGroovy(String gradle) =>
    gradle.contains(lintMarker) ? gradle : '$gradle$_groovy';
