import '../../claude_api/data/claude_client.dart';
import '../../claude_api/domain/claude_error.dart';
import '../../claude_api/domain/claude_request.dart';
import '../../claude_api/domain/sse.dart';
import '../domain/coach_model.dart';
import '../domain/koc_arac_tanimlari.dart';
import '../domain/koc_web.dart';
import '../domain/koc_yol.dart' show kocDevretAdi;

/// Bir turda en çok bu kadar araç döngüsü (sonsuz döngüye karşı).
const kocAracDongusuSiniri = 8;

/// Claude ile koç. İsteğin düzeni [istekKur]'dadır. Anahtar [anahtar] işlevinden çağrı anında alınır; burada SAKLANMAZ.
///
/// Araç döngüsü: yanıt `tool_use` ile biterse araçlar çalışır, asistan turu (düşünme blokları
/// dahil) OLDUĞU GİBİ ve tüm `tool_result` blokları TEK kullanıcı mesajında geri gönderilir.
/// Araçlar yalnız `stop_reason == tool_use` iken ve girdileri sağlam ayrıştıysa çalışır.
class ClaudeCoachModel implements CoachModel {
  ClaudeCoachModel({
    required this.client,
    required this.anahtar,
    this.model = KocModelSecimi.sonnet,
    this.maxTokens = 16000,
    this.effort = 'medium',
    this.bekle = _bekle,
    this.otomatikDeneme = const [Duration(seconds: 1), Duration(seconds: 3)],
  });

  final ClaudeClient client;
  final Future<ApiKey?> Function() anahtar;
  final KocModelSecimi model;

  /// Bir döngüdeki en çok çıktı (düşünme + metin + araç girdisi). Ders programı gibi uzun
  /// araç girdileri 4096'ya sığmıyordu.
  final int maxTokens;
  final String effort;

  /// Kopan döngü kendiliğinden bu aralıklarla yeniden denenir; sonra [KocYarimKaldi] atılır.
  final List<Duration> otomatikDeneme;

  /// Testte beklemesiz.
  final Future<void> Function(Duration) bekle;

  static Future<void> _bekle(Duration d) => Future<void>.delayed(d);

  @override
  String get kaynak => 'claude';

  /// Sunucu konuşma ortası `system` mesajını kabul etmezse (yedek model gibi) eski düzene geçilir:
  /// değişen bağlam üstteki sisteme girer, konuşma önbelleği o oturumda çalışmaz.
  bool _eskiDuzen = false;

  /// İstek gövdesi (testte denetlenir). [ekMesajlar]: araç döngüsünün biriktirdiği turlar.
  ///
  /// Düzen önbellek içindir: önce değişmeyenler (araçlar, kurallar, proje), sonra seyrek değişen
  /// bağlam ([KocIstek.yavas]), sonra konuşma, en sonda HER istekte değişen bağlam
  /// ([KocIstek.degisken]) ayrı bir `system` mesajı. Böylece bir önceki turun her şeyi önbellekten
  /// okunur. İşaretler (en çok 4): değişmeyenlerin sonu, seyrek bağlam, son öğrenci mesajı ve YALNIZ
  /// araç adımlarında isteğin sonu; ilk istekte sona işaret koymak boşuna yazma ücreti demektir.
  ///
  /// Fotoğraflı mesaj bir sonraki turda fotoğrafsız gider: kendisi yalnız araç adımları için beş dakika
  /// tutulur, uzun süreli işaret ondan önceki mesajdadır.
  ClaudeRequest istekKur(ApiKey key, KocIstek istek, {List<ClaudeChatMessage> ekMesajlar = const [], bool aracsiz = false}) {
    final onbellekli = !istek.tekSefer && !istek.onbelleksiz;
    final ortada = !_eskiDuzen && istek.mesajlar.isNotEmpty && istek.mesajlar.last.rol == 'user';
    final son = istek.mesajlar.length - 1;
    final gorselli = son >= 0 && istek.mesajlar[son].gorseller.isNotEmpty;
    return buildClaudeChatRequest(
      key: key,
      model: _kimlik(istek),
      system: [
        ..._sistem(istek),
        if (!ortada) ClaudeSystemBlock(istek.degisken),
      ],
      messages: [
        for (final (i, t) in istek.mesajlar.indexed)
          ClaudeChatMessage(
            t.rol,
            i == son && ortada && onbellekli
                ? _isaretli(gorselliIcerik(t.metin, t.gorseller), istek.birSaat && !gorselli)
                : i == son - 1 && gorselli && ortada && onbellekli && ekMesajlar.isEmpty
                    ? _isaretli(gorselliIcerik(t.metin, t.gorseller), istek.birSaat)
                    : (t.gorseller.isEmpty ? t.metin : gorselliIcerik(t.metin, t.gorseller)),
          ),
        if (ortada) ClaudeChatMessage('system', istek.degisken),
        ...ekMesajlar,
      ],
      tools: istek.araclar,
      toolsOff: aracsiz,
      maxTokens: maxTokens,
      effort: effort,
      cacheMessages: onbellekli && (!ortada || ekMesajlar.isNotEmpty),
      // Haiku reddederse sunucuda yedek model yoktur; mesajı güçlü model alır.
      fallback: !istek.kucuk,
    );
  }

  String _kimlik(KocIstek istek) => istek.kucuk ? claudeHaikuModel : model.modelKimligi;

  /// Önbellekte uzun süre duran konuşma: fotoğraflı son mesaj hariç.
  static List<KocTur> sicakTurlar(List<KocTur> l) => l.isNotEmpty && l.last.gorseller.isNotEmpty ? l.sublist(0, l.length - 1) : l;

  /// [istekKur]'un kurduğu isteğin önbellekteki başı, cevap istemeden: süreyi tazeler. Bütün alanlar
  /// aynı olmalı; tek harf değişse önbellek tutmaz. [KocIstek.mesajlar] = [sicakTurlar].
  ClaudeRequest tazeleKur(ApiKey key, KocIstek istek) => buildClaudeChatRequest(
        key: key,
        model: model.modelKimligi,
        system: _sistem(istek),
        messages: [
          for (final (i, t) in istek.mesajlar.indexed)
            ClaudeChatMessage(t.rol, i == istek.mesajlar.length - 1 ? _isaretli(gorselliIcerik(t.metin, const []), istek.birSaat) : t.metin),
          // Konuşma koçun sözüyle bitemez; işaretten sonrası önbelleğe girmez.
          if (istek.mesajlar.last.rol != 'user') const ClaudeChatMessage('user', '.'),
        ],
        tools: istek.araclar,
        maxTokens: 0,
        stream: false,
        eager: true,
        effort: effort,
        fallback: false,
      );

  Future<KocToken?> tazele(KocIstek istek) async {
    final key = await anahtar();
    if (key == null || istek.mesajlar.isEmpty) return null;
    final u = await client.tazele(tazeleKur(key, istek));
    return KocToken(input: u.inputTokens, output: u.outputTokens, cacheRead: u.cacheReadInputTokens, cacheCreation: u.cacheCreationInputTokens, cacheSaat: u.cacheCreation1hInputTokens);
  }

  List<ClaudeSystemBlock> _sistem(KocIstek istek) => [
        // Proje varsa işaret onun sonunda: kurallar yine önbellekten okunur (geriye bakış).
        ClaudeSystemBlock(istek.kurallar, cache: istek.proje == null && !istek.onbelleksiz, birSaat: istek.birSaat),
        if (istek.proje != null) ClaudeSystemBlock(istek.proje!, cache: !istek.onbelleksiz, birSaat: istek.birSaat),
        if (istek.yavas.isNotEmpty) ClaudeSystemBlock(istek.yavas, cache: !istek.tekSefer && !istek.onbelleksiz, birSaat: istek.birSaat),
      ];

  /// Son bloğa önbellek işareti koyar.
  static Object _isaretli(List<Map<String, Object?>> bloklar, bool birSaat) =>
      bloklar.isEmpty ? '' : [...bloklar.take(bloklar.length - 1), {...bloklar.last, 'cache_control': onbellekIsareti(birSaat: birSaat)}];

  static bool _yenidenDenenir(ClaudeApiException e) =>
      e.kind == ClaudeErrorKind.network ||
      e.kind == ClaudeErrorKind.stream ||
      e.kind == ClaudeErrorKind.timeout ||
      e.kind == ClaudeErrorKind.overloaded ||
      e.kind == ClaudeErrorKind.server;

  /// Yeniden denerken ekranda yazan kısa neden (hepsi "bağlantı koptu" değildir).
  static String _kisaNeden(ClaudeApiException e) => switch (e.kind) {
        ClaudeErrorKind.network => 'Claude\'a ulaşılamadı',
        ClaudeErrorKind.timeout => e.kod == 'yukleme' ? 'Yükleme takıldı' : 'Claude yanıt vermedi',
        ClaudeErrorKind.overloaded => 'Claude şu an yoğun',
        ClaudeErrorKind.server => 'Claude sunucusunda sorun var',
        _ => 'Bağlantı koptu',
      };

  static String? _girdiHatasi(KocIstek istek, ClaudeToolUse t) {
    // Kayıtlar araç olarak gönderilmez ama koç birini araç gibi çağırırsa da çalışır.
    for (final d in [...istek.araclar, ...kocAracTanimlari]) {
      if (d.name == t.name) return aracGirdiHatasi(d.inputSchema, t.input);
    }
    return null;
  }

  /// Tek istek; kopma olursa (bu döngünün araçları henüz çalışmamıştır) aynı istek yeniden gider.
  Future<ClaudeReply> _dongu(ApiKey key, KocIstek istek, KocDevam d,
      {bool aracsiz = false, void Function(String parca)? onText, void Function(String metin)? onSifirla, void Function(String? adim)? onAdim, KocIptal? iptal}) async {
    for (var deneme = 0;; deneme++) {
      if (iptal?.istendi ?? false) throw KocDurduruldu(d);
      var ilk = true;
      try {
        d.istek++;
        return await client.send(istekKur(key, istek, ekMesajlar: d.ek, aracsiz: aracsiz), iptal: iptal?.olunca, onText: (p) {
          if (ilk) {
            if (d.metinler.isNotEmpty) onText?.call('\n\n');
            onAdim?.call(null);
          }
          ilk = false;
          onText?.call(p);
        });
      } on ClaudeIptalEdildi {
        throw KocDurduruldu(d);
      } on ClaudeApiException catch (e) {
        if (e.kod == 'sistem-rolu' && !_eskiDuzen) {
          _eskiDuzen = true;
          deneme--;
          continue;
        }
        if (!_yenidenDenenir(e)) rethrow;
        // Yarım akan metin ekrandan geri alınır; tamamlanmış döngüler kalır.
        onSifirla?.call(d.yazilan);
        if (deneme >= otomatikDeneme.length) throw KocYarimKaldi(e, d);
        onAdim?.call('${_kisaNeden(e)}, yeniden deniyor…');
        await (iptal == null ? bekle(otomatikDeneme[deneme]) : Future.any([bekle(otomatikDeneme[deneme]), iptal.olunca]));
      }
    }
  }

  Future<KocAracCevabi> _aracCalistir(KocIstek istek, ClaudeToolUse t) async {
    if (t.inputError) return const KocAracCevabi('Araç girdisi bozuk JSON; tekrar dene.', hata: true);
    final girdiHatasi = _girdiHatasi(istek, t);
    if (girdiHatasi != null) return KocAracCevabi('Geçersiz girdi: $girdiHatasi. Düzeltip tekrar dene.', hata: true);
    final calistir = istek.aracCalistir;
    if (calistir == null) return const KocAracCevabi('Bu sohbette araç yok.', hata: true);
    return calistir(t.name, t.input);
  }

  @override
  Future<KocYanit> yanitla(KocIstek istek,
      {void Function(String parca)? onText, void Function(String metin)? onSifirla, void Function(String? adim)? onAdim, KocDevam? devam, KocIptal? iptal}) async {
    final key = await anahtar();
    if (key == null) throw const ClaudeApiException(ClaudeErrorKind.invalidKey);
    final d = devam ?? KocDevam();
    if (devam != null) onSifirla?.call(d.yazilan);
    if (d.bitti case final b?) return _yanit(d, b);
    ClaudeReply reply;
    onAdim?.call(istek.mesajlar.isNotEmpty && istek.mesajlar.last.gorseller.isNotEmpty && d.dongu == 0 ? 'Fotoğrafa bakıyor…' : 'Düşünüyor…');
    while (true) {
      if (d.asistanBloklari == null) {
        // Sınıra gelindi: son istekte araç çağıramaz, topladığıyla cevap yazar (öğrenci cevapsız kalmaz).
        final sonAdim = d.dongu >= kocAracDongusuSiniri;
        final r = reply = await _dongu(key, istek, d, aracsiz: sonAdim, onText: onText, onSifirla: onSifirla, onAdim: onAdim, iptal: iptal);
        final u = r.usage;
        if (u != null) {
          d.input += u.inputTokens;
          d.output += u.outputTokens;
          d.cacheRead += u.cacheReadInputTokens;
          d.cacheCreation += u.cacheCreationInputTokens;
          d.cacheSaat += u.cacheCreation1hInputTokens ?? (istek.birSaat ? u.cacheCreationInputTokens : 0);
        }
        // Küçük model devretti ya da reddetti: yazdıkları atılır, mesaj baştan güçlü modele gider.
        if (istek.devredilir && (r.refused || r.toolUses.any((t) => !t.inputError && okumaCoz(t.name, t.input).ad == kocDevretAdi))) {
          onSifirla?.call('');
          return KocYanit(metin: '', model: claudeHaikuModel, kaynak: kaynak, token: d.token, istek: d.istek, devret: true);
        }
        if (r.text.trim().isNotEmpty) d.metinler.add(r.text.trim());
        if (sonAdim || r.stopReason != 'tool_use' || r.toolUses.isEmpty) {
          d.sonBloklar = r.blocks;
          break;
        }
        d.asistanBloklari = r.blocks;
        d.bekleyenAraclar = r.toolUses;
        d.aracSonuclari.clear();
        await d.kaydet?.call();
      }
      for (final t in d.bekleyenAraclar) {
        if (d.aracSonuclari.containsKey(t.id)) continue; // kapanmadan önce çalışmıştı
        if (iptal?.istendi ?? false) throw KocDurduruldu(d);
        onAdim?.call(kocAdimEtiketi(okumaCoz(t.name, t.input).ad));
        final c = await _aracCalistir(istek, t);
        if (!c.hata && c.ozet != null) d.islemler.add(c.ozet!);
        d.aracSonuclari[t.id] = {
          'type': 'tool_result',
          'tool_use_id': t.id,
          'content': c.gorseller.isEmpty ? c.metin : gorselliIcerik(c.metin, c.gorseller),
          if (c.hata) 'is_error': true,
        };
        await d.kaydet?.call();
      }
      // Asistan turu ve sonuçları BİRLİKTE eklenir: kopma bu satırdan sonra olursa bir sonraki
      // döngüden sürer, araçlar yeniden çalışmaz.
      d.ek
        ..add(ClaudeChatMessage('assistant', d.asistanBloklari!))
        ..add(ClaudeChatMessage('user', [for (final t in d.bekleyenAraclar) d.aracSonuclari[t.id]!]));
      d.asistanBloklari = null;
      d.bekleyenAraclar = const [];
      d.aracSonuclari.clear();
      d.dongu++;
      await d.kaydet?.call();
      onAdim?.call('Düşünüyor…');
    }
    final b = d.bitti = (model: reply.model ?? _kimlik(istek), reddedildi: reply.refused, kesildi: reply.truncated);
    await d.kaydet?.call();
    return _yanit(d, b);
  }

  KocYanit _yanit(KocDevam d, ({String model, bool reddedildi, bool kesildi}) b) => KocYanit(
        metin: d.metinler.join('\n\n'),
        model: b.model,
        kaynak: kaynak,
        token: d.token,
        reddedildi: b.reddedildi,
        kesildi: b.kesildi,
        islemler: d.islemler,
        istek: d.istek,
      );
}

/// Arka plan işleri için araçsız, geçmişsiz tek istek (sohbet özeti Haiku ile, kontrol mesajı koçun
/// modeliyle). Anahtar yalnız bu dosyada görülür; koçun öbür kodu anahtarı bilmez. Anahtar yoksa null döner.
class ClaudeTekIstek {
  ClaudeTekIstek({required this.client, required this.anahtar});
  final ClaudeClient client;
  final Future<ApiKey?> Function() anahtar;

  Future<({String metin, KocToken token, bool reddedildi})?> yaz({required String sistem, required String metin, int maxTokens = 1024, String model = claudeHaikuModel}) async {
    final key = await anahtar();
    if (key == null) return null;
    final reply = await client.send(buildClaudeChatRequest(
      key: key,
      model: model,
      system: [ClaudeSystemBlock(sistem, cache: model == claudeHaikuModel)],
      messages: [ClaudeChatMessage('user', metin)],
      maxTokens: maxTokens,
      effort: 'low',
      fallback: false,
    ));
    final u = reply.usage;
    return (
      metin: reply.text,
      token: u == null ? const KocToken() : KocToken(input: u.inputTokens, output: u.outputTokens, cacheRead: u.cacheReadInputTokens, cacheCreation: u.cacheCreationInputTokens),
      reddedildi: reply.refused,
    );
  }

  /// Koçun tek sorusunu web'de arar. İsteğe yalnız [soru] ve gün girer; öğrenciye ait hiçbir şey ve koçun
  /// araçları girmez ([koc_web.dart]). Anahtar yoksa null.
  Future<WebCevabi?> webAra({required String soru, required DateTime simdi, required int enCok, Future<void>? iptal}) async {
    final key = await anahtar();
    if (key == null) return null;
    final mesajlar = [ClaudeChatMessage('user', webSorusu(soru, simdi))];
    final bloklar = <Map<String, Object?>>[];
    var arama = 0;
    var token = const KocToken();
    // Uzun süren arama `pause_turn` ile bölünebilir: aynı bloklarla sürdürülür.
    for (var i = 0; i < 3; i++) {
      final r = await client.send(
        buildClaudeChatRequest(
          key: key,
          model: claudeHaikuModel,
          system: const [ClaudeSystemBlock(webIstemi)],
          messages: mesajlar,
          serverTools: [webAramaAraci(enCok)],
          maxTokens: 4000,
          fallback: false,
        ),
        iptal: iptal,
      );
      bloklar.addAll(r.blocks);
      if (r.usage case final u?) {
        arama += u.webSearches;
        token = KocToken(input: token.input + u.inputTokens, output: token.output + u.outputTokens, cacheRead: token.cacheRead + u.cacheReadInputTokens, cacheCreation: token.cacheCreation + u.cacheCreationInputTokens);
      }
      if (r.stopReason != 'pause_turn') break;
      mesajlar.add(ClaudeChatMessage('assistant', r.blocks));
    }
    return webCevabiOku(bloklar, arama: arama, token: token);
  }
}
