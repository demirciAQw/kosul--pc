import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/alt_bosluk.dart';
import '../domain/koc_rehber.dart' show kocButunKurallar;
import '../domain/koc_sistem_istemi.dart';
import '../koc_providers.dart';

/// Koçun yönergesi: oku, değiştir, Sıfırla ile özgün hâline dön. Teknik kurallar yalnız okunur.
class KocYonergeScreen extends ConsumerStatefulWidget {
  const KocYonergeScreen({super.key});

  @override
  ConsumerState<KocYonergeScreen> createState() => _KocYonergeScreenState();
}

class _KocYonergeScreenState extends ConsumerState<KocYonergeScreen> {
  final _metin = TextEditingController();

  /// Kayıtlı hâli; null: daha okunmadı.
  String? _kayitli;

  @override
  void initState() {
    super.initState();
    _oku();
    _metin.addListener(() => setState(() {}));
  }

  Future<void> _oku() async {
    final m = await ref.read(kocAyarDeposuProvider).yonergeOku() ?? kocYonergeOzgun;
    if (!mounted) return;
    _kayitli = m;
    _metin.text = m;
  }

  @override
  void dispose() {
    _metin.dispose();
    super.dispose();
  }

  String get _yeni => _metin.text.trim();
  bool get _degisti => _kayitli != null && _yeni != _kayitli;

  void _bildir(String m) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  Future<void> _kaydet() async {
    final m = _yeni;
    await ref.read(kocAyarDeposuProvider).yonergeYaz(m);
    if (!mounted) return;
    setState(() => _kayitli = m);
    FocusScope.of(context).unfocus();
    _bildir('Kaydedildi. Koç bir sonraki mesajından başlayarak buna uyar.');
  }

  Future<bool> _sor(String baslik, String govde, String evet) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(baslik),
          content: Text(govde),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
            FilledButton(key: const Key('yonerge-onay'), onPressed: () => Navigator.pop(c, true), child: Text(evet)),
          ],
        ),
      ) ??
      false;

  Future<void> _sifirla() async {
    if (!await _sor('İlk hâline dönsün mü?', 'Yazdığın değişiklikler silinir. Koç özgün yönergesiyle çalışır.', 'Sıfırla')) return;
    await ref.read(kocAyarDeposuProvider).yonergeSifirla();
    if (!mounted) return;
    _kayitli = kocYonergeOzgun;
    _metin.text = kocYonergeOzgun;
    _bildir('İlk hâline döndü.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final token = yonergeToken(_metin.text), ozgun = yonergeToken(kocYonergeOzgun);
    final uzun = _yeni.length > kocYonergeEnUzun;
    final hazir = _kayitli != null;
    final ozgunMu = _yeni == kocYonergeOzgun && _kayitli == kocYonergeOzgun;
    return PopScope(
      canPop: !_degisti,
      onPopInvokedWithResult: (cikti, _) async {
        if (cikti) return;
        if (await _sor('Kaydetmeden çıkılsın mı?', 'Son değişikliklerin kaybolur.', 'Çık') && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Koçun yönergesi'),
          actions: [TextButton(key: const Key('yonerge-sifirla'), onPressed: !hazir || ozgunMu ? null : _sifirla, child: const Text('Sıfırla'))],
        ),
        body: ListView(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + altBosluk(context)),
          children: [
            Text('Koç nasıl düşüneceğini, konuşacağını ve soru çözeceğini buradan okur. İstediğin yeri değiştir, sil ya da ekle. Uygulama güncellenince yazdıkların kalır.', style: theme.textTheme.bodyMedium),
            const SizedBox(height: 12),
            TextField(
              key: const Key('yonerge-metin'),
              controller: _metin,
              enabled: hazir,
              minLines: 12,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                errorText: uzun ? '${_yeni.length - kocYonergeEnUzun} harf fazla (en çok $kocYonergeEnUzun)' : (hazir && _yeni.isEmpty ? 'Boş kalamaz. İlk hâli için Sıfırla\'ya bas.' : null),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              ozgunMu
                  ? 'Her mesajda yaklaşık $token token. Değiştirmediğin sürece koça aynı metnin İngilizcesi gider, daha az yer tutar.'
                  : 'Her mesajda yaklaşık $token token; özgünü $ozgun. Metin aynı kaldıkça arka arkaya mesajlarda ücretinin onda biri yazılır.',
              key: const Key('yonerge-token'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            FilledButton(key: const Key('yonerge-kaydet'), onPressed: _degisti && !uzun && _yeni.isNotEmpty ? _kaydet : null, child: const Text('Kaydet')),
            const SizedBox(height: 16),
            Card(
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                key: const Key('yonerge-teknik'),
                title: const Text('Teknik kurallar'),
                subtitle: const Text('Yalnız okunur. Rehberler koça yalnız gereken mesajda gider, gerisi her mesajda.'),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [SelectableText(kocButunKurallar, style: theme.textTheme.bodySmall)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
