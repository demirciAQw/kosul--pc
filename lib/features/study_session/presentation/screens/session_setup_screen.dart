import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes.dart';
import '../../../../core/di/core_providers.dart';
import '../../../../core/text/turkish_text.dart';
import '../../../curriculum/curriculum_providers.dart';
import '../../../curriculum/domain/curriculum.dart';
import '../../../curriculum/domain/yks.dart';
import '../../../library/domain/library.dart';
import '../../../library/library_providers.dart';
import '../../domain/study_session.dart';
import '../../study_session_providers.dart';
import '../widgets/topic_selection_view.dart';

enum _Mode { book, free }

/// Oturumu başlatır (sayaç izni + kayıt) ve etkin oturum ekranına geçer. Başladıysa true.
/// [yerineGec]: bulunulan sayfanın yerine geçsin (kurulum ekranı) ya da üstüne açılsın.
Future<bool> oturumuBaslat(BuildContext context, WidgetRef ref, List<SessionItemDraft> drafts, {bool yerineGec = false}) async {
  final messenger = ScaffoldMessenger.of(context);
  final router = GoRouter.of(context);
  try {
    await ref.read(sessionChronometerProvider).requestPermission();
    await ref.read(startStudySessionProvider).call(drafts);
    unawaited(yerineGec ? router.pushReplacement(AppRoutes.activeSession) : router.push(AppRoutes.activeSession));
    return true;
  } on StudySessionException catch (e) {
    messenger.showSnackBar(SnackBar(
      content: Text(e.message),
      action: e is SessionAlreadyRunningException
          ? SnackBarAction(label: 'Oturuma dön', onPressed: () => router.push(AppRoutes.activeSession))
          : null,
    ));
    return false;
  }
}

/// "Ne çalışacaksın?": kitaptan ve kitapsız seçimler TEK listede birikir (birden çok kitap ve
/// ders), BAŞLA hepsini tek oturumda başlatır. [hazir]: koçun hazırladığı bölümler.
class SessionSetupScreen extends ConsumerStatefulWidget {
  const SessionSetupScreen({super.key, this.hazir = const []});
  final List<SessionItemDraft> hazir;

  @override
  ConsumerState<SessionSetupScreen> createState() => _SessionSetupScreenState();
}

class _SessionSetupScreenState extends ConsumerState<SessionSetupScreen> {
  _Mode _mode = _Mode.book;
  bool _starting = false;
  late final List<SessionItemDraft> _secilen = [...widget.hazir];
  // Ağaç seçimini sıfırlamak için: her eklemede yeni anahtar.
  var _surum = 0;

  void _ekle(List<SessionItemDraft> d) {
    if (d.isEmpty) return;
    setState(() {
      _secilen.addAll(d);
      _surum++;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(d.length == 1 ? 'Eklendi: ${d.first.label}' : '${d.length} bölüm eklendi'), duration: const Duration(seconds: 1)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Ne çalışacaksın?')),
      body: Column(
        children: [
          if (_secilen.isNotEmpty)
            Container(
              width: double.infinity,
              color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.5),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (var i = 0; i < _secilen.length; i++)
                    InputChip(
                      key: ValueKey('secilen-$i'),
                      avatar: Icon(_secilen[i].bookId == null ? Icons.edit_note_rounded : Icons.menu_book_outlined, size: 18),
                      label: Text(_secilen[i].label, overflow: TextOverflow.ellipsis),
                      onDeleted: () => setState(() => _secilen.removeAt(i)),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_Mode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: _Mode.book, label: Text('Kitaptan'), icon: Icon(Icons.menu_book_outlined)),
                  ButtonSegment(value: _Mode.free, label: Text('Kitapsız'), icon: Icon(Icons.edit_note_rounded)),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
            ),
          ),
          Expanded(
            child: _mode == _Mode.book
                ? TopicSelectionView(
                    key: ValueKey('kitap-$_surum'),
                    actionLabel: 'EKLE',
                    actionIcon: Icons.add_rounded,
                    onSubmit: _ekle,
                  )
                : _FreeSessionForm(key: ValueKey('serbest-$_surum'), busy: false, actionLabel: 'EKLE', onStart: _ekle),
          ),
          Material(
            color: theme.colorScheme.primaryContainer,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _secilen.isEmpty ? 'Seçmeden de başlayabilirsin' : '${_secilen.length} bölüm seçili',
                        style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onPrimaryContainer),
                      ),
                    ),
                    FilledButton.icon(
                      key: const Key('oturum-basla'),
                      onPressed: _starting ? null : _start,
                      icon: _starting
                          ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.play_arrow_rounded),
                      label: const Text('BAŞLA'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _start() async {
    setState(() => _starting = true);
    final drafts = _secilen.isEmpty
        ? const [SessionItemDraft(label: 'Çalışma', pages: [], activity: StudyActivity.other)]
        : List<SessionItemDraft>.of(_secilen);
    try {
      // Kurulum sayfasının yerine geçer: geri tuşu ana ekrana döner.
      await oturumuBaslat(context, ref, drafts, yerineGec: true);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }
}

/// Kitap olmadan: ders (birden çok olabilir), konu ve ne yapılacağı; hiçbiri zorunlu değil.
/// Video, konu anlatımı, PDF test, okul ödevi… süre yine analize sayılır.
class _FreeSessionForm extends ConsumerStatefulWidget {
  const _FreeSessionForm({super.key, required this.busy, required this.onStart, this.actionLabel = 'BAŞLA'});

  final bool busy;
  final String actionLabel;
  final ValueChanged<List<SessionItemDraft>> onStart;

  @override
  ConsumerState<_FreeSessionForm> createState() => _FreeSessionFormState();
}

class _FreeSessionFormState extends ConsumerState<_FreeSessionForm> {
  final _note = TextEditingController();
  final Set<String> _subjects = {};
  String? _topicId;
  StudyActivity _activity = StudyActivity.lecture;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final curriculum = ref.watch(curriculumProvider).value ?? const <CurriculumNode>[];
    final books = ref.watch(libraryProvider).value ?? const <Book>[];
    final subjects = allSubjectKeys(extra: [
      for (final n in curriculum) n.subjectLabel,
      for (final b in books) subjectKey(b.examType, b.subject),
    ]);
    // Konu yalnız tek ders seçiliyken sorulur.
    final single = _subjects.length == 1 ? _subjects.first : null;
    final topics = single == null
        ? const <CurriculumNode>[]
        : depthFirst(curriculum.where((n) => n.subjectLabel == single));

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Text(
                'Video, konu anlatımı, PDF test ya da okul ödevi: hiçbir şey seçmeden de sayacı başlatabilirsin. '
                'Ders seçersen (birden çok olabilir) süre derse göre analize sayılır.',
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 20),
              Text('Ders (isteğe bağlı, birden çok seçebilirsin)', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final sub in subjects)
                    FilterChip(
                      label: Text(sub),
                      selected: _subjects.contains(sub),
                      onSelected: (on) => setState(() {
                        on ? _subjects.add(sub) : _subjects.remove(sub);
                        _topicId = null;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (topics.isNotEmpty)
                DropdownMenu<String>(
                  key: ValueKey('free-topic-$single'),
                  initialSelection: _topicId,
                  expandedInsets: EdgeInsets.zero,
                  menuHeight: 360,
                  label: const Text('Konu (isteğe bağlı)'),
                  enableFilter: true,
                  requestFocusOnTap: true,
                  filterCallback: (entries, filter) {
                    final q = normalizeTr(filter);
                    return q.isEmpty ? entries : entries.where((e) => normalizeTr(e.label).contains(q)).toList();
                  },
                  dropdownMenuEntries: [
                    for (final t in topics)
                      DropdownMenuEntry(
                        value: t.id,
                        label: t.title,
                        labelWidget: Padding(
                          padding: EdgeInsetsDirectional.only(start: t.depth * 16.0),
                          child: Text(t.title),
                        ),
                      ),
                  ],
                  onSelected: (id) => setState(() => _topicId = id),
                ),
              const SizedBox(height: 20),
              Text('Ne yapacaksın?', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final a in StudyActivity.values)
                    ChoiceChip(
                      label: Text(a.label),
                      selected: _activity == a,
                      onSelected: (_) => setState(() => _activity = a),
                    ),
                ],
              ),
              if (_activity.hasQuestions)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Bitirince doğru, yanlış ve boşlarını girersin; yanlışları optik formla işaretleyebilirsin.',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
              const SizedBox(height: 20),
              TextField(
                controller: _note,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Açıklama (isteğe bağlı)',
                  hintText: 'Örn. Türev konu anlatımı videosu',
                ),
              ),
            ],
          ),
        ),
        Material(
          color: theme.colorScheme.surfaceContainer,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _subjects.isEmpty ? _activity.label : '${_activity.label} · ${_subjects.length} ders',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: widget.busy ? null : () => _start(curriculum),
                    icon: widget.busy
                        ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Icon(widget.actionLabel == 'BAŞLA' ? Icons.play_arrow_rounded : Icons.add_rounded),
                    label: Text(widget.actionLabel),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _start(List<CurriculumNode> curriculum) {
    final note = _note.text.trim();
    final subjects = _subjects.toList();
    final topic = subjects.length == 1 ? curriculum.where((n) => n.id == _topicId).firstOrNull : null;
    String labelFor(String? subject) {
      final what = [if (subject != null) subject, if (topic != null) topic.title].join(' › ');
      if (note.isEmpty) return what.isEmpty ? _activity.label : '${_activity.label}: $what';
      return what.isEmpty ? note : '$note ($what)';
    }

    // Ders seçilmediyse tek, dersiz blok; seçildiyse her ders için bir blok.
    widget.onStart([
      for (final sub in subjects.isEmpty ? <String?>[null] : subjects)
        SessionItemDraft(
          label: labelFor(sub),
          pages: const [],
          subject: sub,
          mebNodeId: topic?.id,
          activity: _activity,
        ),
    ]);
  }
}
