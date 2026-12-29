import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/platform.dart';
import 'data/api_key_store.dart';
import 'data/claude_client.dart';
import 'data/toplu_api.dart';
import 'domain/claude_request.dart';

/// Anahtarı çağrı anında okuyan işlev (koç gibi tüketiciler depoyu hiç görmez; saklamazlar).
final claudeAnahtarOkuyucuProvider = Provider<Future<ApiKey?> Function()>((ref) => () => ref.read(apiKeyStoreProvider).read());

/// Anahtar deposu: Android Keystore ya da Linux 0600 dosyası. Testte override edilir.
final apiKeyStoreProvider = Provider<ApiKeyStore>((ref) {
  if (isAndroid) return AndroidApiKeyStore();
  if (isLinuxDesktop) return LinuxFileApiKeyStore.standard();
  return const UnsupportedApiKeyStore();
});

/// Toplu işlem ve ücretsiz token sayımı (MEB kitaplarının okunması).
final topluApiProvider = Provider<TopluApi>((ref) => IoTopluApi(ref.watch(claudeAnahtarOkuyucuProvider)));

final claudeClientProvider = Provider<ClaudeClient>((ref) => ClaudeClient());

/// Kayıtlı anahtarın MASKELİ gösterimi (`sk-ant-…abcd`); yoksa null. Anahtarın
/// kendisi arayüz durumuna hiç girmez.
final claudeKeyMaskProvider = FutureProvider.autoDispose<String?>((ref) async {
  final store = ref.watch(apiKeyStoreProvider);
  try {
    final ApiKey? k = await store.read();
    return k?.masked;
  } on ApiKeyStoreException catch (e) {
    throw e.message;
  }
});
