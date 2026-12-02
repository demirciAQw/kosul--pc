import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/di/core_providers.dart';
import '../data/ollama_coach_model.dart';
import '../domain/coach_model.dart';
import '../domain/koc_ayarlar.dart';
import '../domain/koc_kullanim.dart';
import '../koc_providers.dart';

String _sayi(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

/// Ayarlar: koç kartı (model, günlük sınır, bugünkü sayaçlar, ikinci görüş kaynağı, Ollama).
/// `ClaudeApiCard`'ın altında durur. API anahtarı burada YOK.
class KocAyarlarKarti extends ConsumerStatefulWidget {
  const KocAyarlarKarti({super.key});

  @override
  ConsumerState<KocAyarlarKarti> createState() => _KocAyarlarKartiState();
}

class _KocAyarlarKartiState extends ConsumerState<KocAyarlarKarti> {
  final _sinir = TextEditingController();
  final _adres = TextEditingController();
  final _model = TextEditingController();
  bool _yuklendi = false;
  String? _ollamaMesaj;
  bool _deniyor = false;

  @override
  void dispose() {
    _sinir.dispose();
    _adres.dispose();
    _model.dispose();
    super.dispose();
  }

  void _doldur(KocAyarlari a) {
    if (_yuklendi) return;
    _yuklendi = true;
    _sinir.text = '${a.gunlukSinir}';
    _adres.text = a.ollamaAdres;
    _model.text = a.ollamaModel;
  }

  Future<void> _kaydet(KocAyarlari a) async {
    final n = int.tryParse(_sinir.text.trim().replaceAll('.', ''));
    await ref.read(kocAyarlarProvider.notifier).guncelle(a.copyWith(
          gunlukSinir: n == null || n < 0 ? a.gunlukSinir : n,
          ollamaAdres: _adres.text.trim(),
          ollamaModel: _model.text.trim().isEmpty ? a.ollamaModel : _model.text.trim(),
        ));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Koç ayarları kaydedildi.')));
  }

  Future<void> _dene() async {
    setState(() {
      _deniyor = true;
      _ollamaMesaj = null;
    });
    try {
      final m = OllamaCoachModel(adres: _adres.text.trim(), model: _model.text.trim());
      await m.yanitla(const KocIstek(kurallar: 'Kısa cevap ver.', degisken: '', mesajlar: [KocTur('user', 'Merhaba')]));
      _ollamaMesaj = 'Bağlantı tamam: Ollama yanıt verdi.';
    } on OllamaHatasi catch (e) {
      _ollamaMesaj = e.mesaj;
    } finally {
      if (mounted) setState(() => _deniyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ayar = ref.watch(kocAyarlarProvider).value;
    final bugun = ref.watch(kocKullanimProvider).value ?? KocKullanimGunu(gun: '');
    final mesajlar = ref.watch(kocSohbetProvider).value ?? const [];
    final sure = gununSohbetSuresi([for (final m in mesajlar) m.zaman], ref.watch(clockProvider)());
    if (ayar != null) _doldur(ayar);
    final a = ayar ?? const KocAyarlari();

    Widget satir(String ad, String deger) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: Row(children: [Expanded(child: Text(ad)), Text(deger, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600))]),
        );

    return Card(
      key: const Key('koc-ayar-karti'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Koç', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text('Koç sohbeti Claude API\'yi doğrudan çağırır (bilgisayar gerekmez). Her istekte kurallar, kısa özet ve son mesajlar gider; gizli kayıtlar gitmez. '
              'Koç sohbeti yedeğe girer, API anahtarı girmez.', style: theme.textTheme.bodySmall),
          const SizedBox(height: 12),
          Text('Model', style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          SegmentedButton<KocModelSecimi>(
            key: const Key('koc-model'),
            showSelectedIcon: false,
            segments: [for (final m in KocModelSecimi.values) ButtonSegment(value: m, label: Text(m.ad))],
            selected: {a.model},
            onSelectionChanged: (s) => ref.read(kocAyarlarProvider.notifier).guncelle(a.copyWith(model: s.first)),
          ),
          if (a.model == KocModelSecimi.fable)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Fable daha pahalıdır ve hesapta 30 gün veri saklama gerekir (sıfır veri saklamada istek reddedilir).', key: const Key('koc-fable-not'), style: theme.textTheme.bodySmall),
            ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('koc-sinir'),
            controller: _sinir,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Günlük token sınırı', helperText: '0 = sınırsız. Dolunca koç "bugünlük yeter" der.'),
          ),
          const SizedBox(height: 12),
          Text('Bugün', style: theme.textTheme.labelLarge),
          Column(key: const Key('koc-sayac'), children: [
            satir('İstek', _sayi(bugun.istek)),
            satir('Girdi (input)', _sayi(bugun.input)),
            satir('Çıktı (output)', _sayi(bugun.output)),
            satir('Önbellek okuma', _sayi(bugun.cacheRead)),
            satir('Önbellek yazma', _sayi(bugun.cacheCreation)),
            satir('Toplam (sınıra sayılan)', _sayi(bugun.sayilan)),
            satir('Sohbet süresi', '${sure.inMinutes} dk'),
          ]),
          const SizedBox(height: 8),
          Container(
            key: const Key('koc-console-uyari'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: theme.colorScheme.tertiaryContainer, borderRadius: BorderRadius.circular(10)),
            child: const Text('Console\'da (console.anthropic.com) aylık harcama limiti koy. Günlük sınır yalnız bu uygulamadaki isteği durdurur.'),
          ),
          const SizedBox(height: 12),
          Text('İkinci görüş kaynağı', style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          SegmentedButton<IkinciGorusKaynagi>(
            key: const Key('koc-ikinci-kaynak'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: IkinciGorusKaynagi.claude, label: Text('Claude')),
              ButtonSegment(value: IkinciGorusKaynagi.ollama, label: Text('Ollama')),
            ],
            selected: {a.ikinciGorus},
            onSelectionChanged: (s) => ref.read(kocAyarlarProvider.notifier).guncelle(a.copyWith(ikinciGorus: s.first)),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              a.ikinciGorus == IkinciGorusKaynagi.claude
                  ? 'Claude: farklı kademe (${ikinciGorusKademesi(a.model).ad}) bağımsız bir istekle yanıtlar.'
                  : 'Ollama: yalnız yerel ağdaki bilgisayarda çalışır ve bilgisayar açık olmalı. Veri yerel ağda ŞİFRESİZ (düz HTTP) gider.',
              style: theme.textTheme.bodySmall,
            ),
          ),
          if (a.ikinciGorus == IkinciGorusKaynagi.ollama) ...[
            const SizedBox(height: 8),
            TextField(key: const Key('koc-ollama-adres'), controller: _adres, decoration: const InputDecoration(labelText: 'Ollama adresi (192.168.1.20 ya da 192.168.1.20:11434)')),
            TextField(key: const Key('koc-ollama-model'), controller: _model, decoration: const InputDecoration(labelText: 'Ollama modeli')),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              FilledButton.tonal(key: const Key('koc-ollama-dene'), onPressed: _deniyor ? null : _dene, child: const Text('Bağlantıyı dene')),
            ]),
            if (_ollamaMesaj != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_ollamaMesaj!, key: const Key('koc-ollama-mesaj'))),
          ],
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerRight, child: FilledButton(key: const Key('koc-ayar-kaydet'), onPressed: () => _kaydet(a), child: const Text('Kaydet'))),
          const Divider(),
          ListTile(
            key: const Key('koc-gizli-link'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.lock_outline),
            title: const Text('Koçtan gizlenenler'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push(AppRoutes.kocGizli),
          ),
          ListTile(
            key: const Key('koc-okuma-link'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('Okuma günlüğü'),
            subtitle: const Text('Koça hangi veri türü ne kadar verildi'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.push(AppRoutes.kocOkuma),
          ),
        ]),
      ),
    );
  }
}
