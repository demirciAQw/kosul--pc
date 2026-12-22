import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../core/utils/formatters.dart';
import '../anlik/anlik_providers.dart';
import '../anlik/domain/anlik.dart';
import '../anlik/presentation/widgets/anlik_tile.dart';
import '../question_bank/domain/question_card.dart';
import '../question_bank/question_bank_providers.dart';

/// Bir etiketin menüsü: o etiketi taşıyan günlük notları ve yanlış sorular, yeniden eskiye.
class EtiketSekmesi extends ConsumerWidget {
  const EtiketSekmesi({super.key, required this.etiketId});
  final String etiketId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notlar = [for (final n in ref.watch(anlikNotesProvider).value ?? const <AnlikNote>[]) if (n.tagIds.contains(etiketId)) n];
    final kartEtiketleri = ref.watch(cardTagsProvider).value ?? const <String, Set<String>>{};
    final sorular = [
      for (final c in ref.watch(allQuestionsProvider).value ?? const <QuestionCard>[])
        if (kartEtiketleri[c.id]?.contains(etiketId) ?? false) c,
    ];
    final ogeler = <(DateTime, Widget)>[
      for (final n in notlar) (n.createdAt, AnlikTile(note: n, onTap: () => context.push(AppRoutes.anlik(n.id)))),
      for (final c in sorular)
        (
          c.createdAt,
          ListTile(
            leading: const Icon(Icons.quiz_outlined),
            title: Text([c.subject, if (c.topicText != null) c.topicText!].join(' › '), maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${c.sourceName} · ${formatShortDate(c.createdAt)}'),
            onTap: () => context.push(AppRoutes.question(c.id)),
          ),
        ),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    if (ogeler.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Bu menüde kayıt yok. Bir nota ya da soruya bu etiketi verince burada görünür; koç da etiketleyebilir.',
              textAlign: TextAlign.center),
        ),
      );
    }
    return ListView(padding: const EdgeInsets.only(bottom: 88), children: [for (final o in ogeler) o.$2]);
  }
}
