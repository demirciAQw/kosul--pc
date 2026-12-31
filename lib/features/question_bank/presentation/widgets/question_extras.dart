import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/di/core_providers.dart';
import '../../../../core/media/photo_capture_service.dart';
import '../../../../core/media/photo_flow.dart';
import '../../domain/question_card.dart';
import '../../domain/question_extra.dart';
import '../../question_bank_providers.dart';
import 'media_image.dart';

/// Tek satırlık ya da çok satırlık yazı sorar; vazgeçilirse null.
Future<String?> askText(BuildContext context, {required String title, String initial = '', String? hint, int lines = 1}) async {
  final c = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('soru-metni'),
        controller: c,
        autofocus: true,
        minLines: lines,
        maxLines: lines == 1 ? 1 : 8,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Kaydet')),
      ],
    ),
  );
  // Pencere kapanma canlandırması bitmeden denetleyici bırakılmaz.
  WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
  return r;
}

/// Verilen türdeki ekler, alt alta.
class QuestionExtrasList extends ConsumerWidget {
  const QuestionExtrasList({super.key, required this.cardId, required this.kind});
  final String cardId;
  final ExtraKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(questionExtrasProvider(cardId)).value ?? const <QuestionExtra>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final e in all)
          if (e.kind == kind)
            Padding(
              key: ValueKey('ek-${e.id}'),
              padding: const EdgeInsets.only(top: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (e.path != null)
                    GestureDetector(
                      onTap: () => openImageZoom(context, e.path!),
                      child: ClipRRect(borderRadius: BorderRadius.circular(16), child: MediaImage(e.path!, fit: BoxFit.fitWidth, cacheWidth: 1440)),
                    ),
                  if (e.body != null) SelectableText(e.body!, style: Theme.of(context).textTheme.bodyLarge),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => _delete(context, ref, e.id),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Kaldır'),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, String id) async {
    final repo = ref.read(questionExtraRepositoryProvider);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bu ek kaldırılsın mı?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Kaldır')),
        ],
      ),
    );
    if (ok == true) await repo.delete(id);
  }
}

/// Soruya fotoğraf, çözüm ya da not ekleme ve test adı.
class QuestionExtraButtons extends ConsumerWidget {
  const QuestionExtraButtons({super.key, required this.card});
  final QuestionCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final test = ref.watch(testNamesProvider).value?[card.id];
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        OutlinedButton.icon(
          key: const Key('ek-soru-foto'),
          onPressed: () => _photo(context, ref, ExtraKind.soru),
          icon: const Icon(Icons.add_a_photo_outlined, size: 18),
          label: const Text('Soru fotoğrafı'),
        ),
        OutlinedButton.icon(
          key: const Key('ek-cozum-foto'),
          onPressed: () => _photo(context, ref, ExtraKind.cozum),
          icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
          label: const Text('Çözüm fotoğrafı'),
        ),
        OutlinedButton.icon(
          key: const Key('ek-cozum-yazi'),
          onPressed: () => _text(context, ref, solution: true),
          icon: const Icon(Icons.edit_note_rounded, size: 18),
          label: const Text('Çözüm yaz'),
        ),
        OutlinedButton.icon(
          key: const Key('ek-not'),
          onPressed: () => _text(context, ref, solution: false),
          icon: const Icon(Icons.sticky_note_2_outlined, size: 18),
          label: const Text('Not ekle'),
        ),
        ActionChip(
          key: const Key('ek-test'),
          avatar: const Icon(Icons.layers_outlined, size: 18),
          label: Text(test == null ? 'Teste ekle' : 'Test: $test'),
          onPressed: () async {
            final repo = ref.read(questionExtraRepositoryProvider);
            final ad = await askText(context, title: 'Hangi test?', initial: test ?? '', hint: 'Aynı adlı sorular bir arada durur');
            if (ad != null) await repo.setTestName([card.id], ad);
          },
        ),
      ],
    );
  }

  Future<void> _photo(BuildContext context, WidgetRef ref, ExtraKind kind) async {
    final capture = ref.read(photoCaptureProvider);
    final media = ref.read(mediaStorageProvider);
    final repo = ref.read(questionExtraRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final source = await askPhotoSource(context);
    if (source == null || !context.mounted) return;
    CapturedPhoto? shot;
    try {
      shot = await capturePhoto(context, capture, source, title: kind == ExtraKind.cozum ? 'Çözümü kırp' : 'Soruyu kırp');
      if (shot == null) return;
      await shot.ready;
      await repo.addPhoto(card.id, kind, shot.path);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('Fotoğraf eklenemedi.')));
    } finally {
      for (final path in shot?.tempFiles ?? const <String>[]) {
        await media.discardTemp(path);
      }
    }
  }

  Future<void> _text(BuildContext context, WidgetRef ref, {required bool solution}) async {
    final repo = ref.read(questionExtraRepositoryProvider);
    final text = await askText(context, title: solution ? 'Çözüm' : 'Not', lines: 3);
    if (text == null) return;
    solution ? await repo.addSolutionText(card.id, text) : await repo.addNote(card.id, text);
  }
}
