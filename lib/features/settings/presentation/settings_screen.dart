import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/alt_bosluk.dart';
import '../../ekran/presentation/ekran_suresi_karti.dart';

import '../../saglik/presentation/saglik_karti.dart';
import '../../koc/presentation/koc_ayarlar_karti.dart';
import '../../../app/palette.dart';
import '../../../app/platform.dart';
import '../../../app/routes.dart';
import '../../../app/widgets/tone_icon.dart';
import '../../claude_api/presentation/claude_api_card.dart';
import '../../ocr/ocr_providers.dart';
import '../domain/settings.dart';
import '../../welcome/welcome_providers.dart';
import '../settings_providers.dart';

/// Ayarlar: araçlar, koç, fotoğraf, görünüm. Alarmlar ve bildirimler kendi sayfalarında.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Ayarlar')),
      body: settings.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Ayarlar okunamadı: $e')),
        data: (s) => _SettingsBody(settings: s),
      ),
    );
  }
}

class _SettingsBody extends ConsumerWidget {
  const _SettingsBody({required this.settings});
  final AppSettings settings;

  Future<void> _change(BuildContext context, WidgetRef ref, AppSettings next) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(settingsProvider.notifier).change(next);
    } on Exception catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Hatırlatıcı kurulamadı: $e')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final s = settings;
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 4, 16, 32 + altBosluk(context)),
      children: [
        _Section('Araçlar'),
        Card(
          child: ListTile(
            key: const Key('settings-tools'),
            leading: ToneIcon(Icons.handyman_outlined, color: KocumColors.blue),
            title: const Text('Araçlar'),
            subtitle: const Text('Analiz, dışa aktarma ve yedek, test oluşturma, koçun değişiklikleri'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push(AppRoutes.tools),
          ),
        ),
        Card(
          child: ListTile(
            key: const Key('settings-koc-dosyalari'),
            leading: ToneIcon(Icons.folder_open_rounded, color: KocumColors.green),
            title: const Text('Koçun dosyaları'),
            subtitle: const Text('Koçun görevleri, tabloları, senin hakkında bildikleri ve ona verdiğin dosyalar'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push(AppRoutes.kocDosyalar),
          ),
        ),
        if (isAndroid)
          Card(
            child: ListTile(
              key: const Key('settings-alarmlar'),
              leading: ToneIcon(Icons.alarm_rounded, color: KocumColors.amber),
              title: const Text('Alarmlar'),
              subtitle: const Text('Ders alarmı, uyanma alarmı, kendi ses dosyan, flaş ve titreşim'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push(AppRoutes.alarmlar),
            ),
          ),
        if (isAndroid)
          Card(
            child: ListTile(
              key: const Key('settings-nobet'),
              leading: ToneIcon(Icons.phonelink_erase_rounded, color: KocumColors.red),
              title: const Text('Odak modu ve telefon nöbeti'),
              subtitle: const Text('Derste, etütte ve DYK\'da seçtiğin uygulamaları kapatır; ödev bitene kadar telefonu bıraktırır'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push(AppRoutes.nobet),
            ),
          ),
        if (isAndroid)
          Card(
            child: ListTile(
              key: const Key('settings-bildirim'),
              leading: ToneIcon(Icons.notifications_active_outlined, color: KocumColors.blue),
              title: const Text('Bildirimler'),
              subtitle: const Text('Bildirim gelmiyorsa nedeni, günün raporu, koçun soruları, hatırlatma saatleri'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push(AppRoutes.bildirimler),
            ),
          ),
        // Claude API (anahtar yalnız Android Keystore / Linux 0600 dosyası).
        if (isAndroid || isLinuxDesktop) const ClaudeApiCard(),
        if (isAndroid || isLinuxDesktop) const KocAyarlarKarti(),
        if (isAndroid) const EkranSuresiKarti(),
        if (isAndroid) const SaglikKarti(),
        _Section('Performans'),
        Card(
          child: SwitchListTile(
            secondary: const ToneIcon(Icons.bolt_rounded, color: KocumColors.amber),
            title: const Text('Hızlı fotoğraf modu'),
            subtitle: const Text(
              'Fotoğraflar daha küçük çözünürlükte işlenir: kırpma ekranı daha çabuk açılır, '
              'kayıt daha çabuk biter. Çok küçük yazılı sorularda netlik biraz azalabilir.',
            ),
            value: s.fastPhotos,
            onChanged: (on) => _change(context, ref, s.copyWith(fastPhotos: on)),
          ),
        ),
        _Section('Arama'),
        Card(
          child: SwitchListTile(
            secondary: const ToneIcon(Icons.manage_search_rounded, color: KocumColors.blue),
            title: const Text('Akıllı arama'),
            subtitle: const Text(
              'Yazım hatalarını tolere eder ("türv" → Türev), tek kelimesi benzeyen soruyu da '
              'bulur ve sonuçları benzerliğe göre sıralar. Kapalıyken birebir metin aranır.',
            ),
            value: s.smartSearch,
            onChanged: (on) => _change(context, ref, s.copyWith(smartSearch: on)),
          ),
        ),
        _Section('Fotoğraftaki metin'),
        const _OcrCard(),
        _Section('Görünüm'),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tema', style: theme.textTheme.titleSmall),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<ThemeMode>(
                    segments: const [
                      ButtonSegment(value: ThemeMode.system, label: Text('Telefon'), icon: Icon(Icons.smartphone_rounded)),
                      ButtonSegment(value: ThemeMode.light, label: Text('Açık'), icon: Icon(Icons.light_mode_outlined)),
                      ButtonSegment(value: ThemeMode.dark, label: Text('Koyu'), icon: Icon(Icons.dark_mode_outlined)),
                    ],
                    selected: {s.themeMode},
                    onSelectionChanged: (v) => _change(context, ref, s.copyWith(themeMode: v.first)),
                  ),
                ),
              ],
            ),
          ),
        ),
        _Section('Hakkında'),
        Card(
          child: ListTile(
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.asset('assets/icon/logo.png', width: 36, height: 36),
            ),
            title: const Text('Koçum'),
            subtitle: const Text('Tüm veriler bu telefonda saklanır.'),
          ),
        ),
        Card(
          child: ListTile(
            key: const Key('settings-welcome'),
            leading: const Icon(Icons.waving_hand_outlined),
            title: const Text('Hoş geldin ekranını tekrar göster'),
            onTap: () {
              context.go(AppRoutes.home);
              ref.read(welcomeSeenProvider.notifier).reset();
            },
          ),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 6),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );
}

/// Fotoğraftaki metni okuma: açma/kapama ve ilerleme.
class _OcrCard extends ConsumerWidget {
  const _OcrCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider).value;
    final records = ref.watch(ocrRecordsProvider).value ?? const {};
    final done = records.values.where((r) => r.ok).length;
    final failed = records.values.where((r) => !r.ok).length;
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            secondary: const ToneIcon(Icons.document_scanner_outlined, color: KocumColors.green),
            title: const Text('Fotoğraflardaki metni oku'),
            subtitle: const Text(
              'Soru ve not fotoğrafları arka planda, telefonda okunur (internet gerekmez). '
              'Soru, şıklar ve metin her soruya bağlı saklanır; arama ve raporlar bunu da kullanır.',
            ),
            value: settings?.ocrEnabled ?? true,
            onChanged: settings == null
                ? null
                : (on) => ref.read(settingsProvider.notifier).change(settings.copyWith(ocrEnabled: on)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '$done fotoğraf okundu${failed > 0 ? ', $failed okunamadı' : ''}.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
