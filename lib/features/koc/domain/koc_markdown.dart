/// Koç cevaplarının hafif Markdown ayrıştırıcısı (saf Dart; paket yok).
///
/// Desteklenen: başlık, paragraf, **kalın**, *italik*, `kod`, ~~üstü çizili~~, bağlantı, iç içe madde ve
/// numaralı liste, yapılacak kutusu, alıntı, çizgi, kod bloğu, tablo ve basit LaTeX (√, kesir, üs
/// Unicode'a çevrilir). Bozuk ya da yarım biçim (akan yanıt) hata vermez, düz yazı olarak kalır.
library;

class MdParca {
  const MdParca(this.metin, {this.kalin = false, this.italik = false, this.kod = false, this.cizili = false, this.baglanti});
  final String metin;
  final bool kalin;
  final bool italik;
  final bool kod;
  final bool cizili;
  final String? baglanti;

  @override
  bool operator ==(Object other) =>
      other is MdParca &&
      other.metin == metin &&
      other.kalin == kalin &&
      other.italik == italik &&
      other.kod == kod &&
      other.cizili == cizili &&
      other.baglanti == baglanti;
  @override
  int get hashCode => Object.hash(metin, kalin, italik, kod, cizili, baglanti);
  @override
  String toString() => 'MdParca($metin${kalin ? ' K' : ''}${italik ? ' İ' : ''}${kod ? ' kod' : ''}${cizili ? ' ç' : ''}${baglanti == null ? '' : ' → $baglanti'})';
}

sealed class MdBlok {
  const MdBlok();
}

class MdParagraf extends MdBlok {
  const MdParagraf(this.parcalar);
  final List<MdParca> parcalar;
}

class MdBaslik extends MdBlok {
  const MdBaslik(this.seviye, this.parcalar);
  final int seviye;
  final List<MdParca> parcalar;
}

class MdMadde extends MdBlok {
  const MdMadde(this.girinti, this.isaret, this.parcalar);

  /// 0: en dış liste.
  final int girinti;

  /// "•", "1.", "☐", "☑"
  final String isaret;
  final List<MdParca> parcalar;
}

class MdKod extends MdBlok {
  const MdKod(this.metin, [this.dil = '']);
  final String metin;
  final String dil;
}

class MdAlinti extends MdBlok {
  const MdAlinti(this.parcalar);
  final List<MdParca> parcalar;
}

class MdTablo extends MdBlok {
  const MdTablo(this.basliklar, this.satirlar);
  final List<List<MdParca>> basliklar;
  final List<List<List<MdParca>>> satirlar;
}

class MdCizgi extends MdBlok {
  const MdCizgi();
}

final _baslik = RegExp(r'^\s{0,3}(#{1,6})\s+(.*?)\s*#*\s*$');
final _madde = RegExp(r'^(\s*)([-*+•]|\d{1,3}[.)])\s+(.*)$');
final _cizgi = RegExp(r'^\s{0,3}([-*_])(\s*\1){2,}\s*$');
final _kodBasi = RegExp(r'^\s*(```+|~~~+)\s*([\w+-]*)');
final _tabloAyrac = RegExp(r'^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$');

List<String> _hucreler(String s) {
  var t = s.trim();
  if (t.startsWith('|')) t = t.substring(1);
  if (t.endsWith('|') && !t.endsWith(r'\|')) t = t.substring(0, t.length - 1);
  return [for (final h in t.split(RegExp(r'(?<!\\)\|'))) h.replaceAll(r'\|', '|').trim()];
}

List<MdBlok> mdCoz(String metin) {
  final satirlar = _blokMatematik(metin.replaceAll('\r\n', '\n')).split('\n');
  final out = <MdBlok>[];
  final paragraf = <String>[];
  void bitir() {
    if (paragraf.isEmpty) return;
    out.add(MdParagraf(mdSatir(paragraf.join('\n'))));
    paragraf.clear();
  }

  var i = 0;
  while (i < satirlar.length) {
    final s = satirlar[i];
    if (s.trim().isEmpty) {
      bitir();
      i++;
      continue;
    }
    final kod = _kodBasi.firstMatch(s);
    if (kod != null) {
      bitir();
      final isaret = kod[1]!.substring(0, 3);
      final govde = <String>[];
      i++;
      while (i < satirlar.length && !satirlar[i].trimLeft().startsWith(isaret)) {
        govde.add(satirlar[i++]);
      }
      i++; // kapanış (akarken henüz yoksa blok sona kadar sürer)
      out.add(MdKod(govde.join('\n'), kod[2] ?? ''));
      continue;
    }
    final b = _baslik.firstMatch(s);
    if (b != null) {
      bitir();
      out.add(MdBaslik(b[1]!.length, mdSatir(b[2]!)));
      i++;
      continue;
    }
    if (_cizgi.hasMatch(s)) {
      bitir();
      out.add(const MdCizgi());
      i++;
      continue;
    }
    if (s.trimLeft().startsWith('>')) {
      bitir();
      final a = <String>[];
      while (i < satirlar.length && satirlar[i].trimLeft().startsWith('>')) {
        a.add(satirlar[i++].trimLeft().substring(1).trimLeft());
      }
      out.add(MdAlinti(mdSatir(a.join('\n'))));
      continue;
    }
    if (s.contains('|') && i + 1 < satirlar.length && satirlar[i + 1].contains('-') && satirlar[i + 1].contains('|') && _tabloAyrac.hasMatch(satirlar[i + 1])) {
      bitir();
      final bas = _hucreler(s);
      final govde = <List<List<MdParca>>>[];
      i += 2;
      while (i < satirlar.length && satirlar[i].contains('|') && satirlar[i].trim().isNotEmpty) {
        final h = _hucreler(satirlar[i++]);
        govde.add([for (var j = 0; j < bas.length; j++) mdSatir(j < h.length ? h[j] : '')]);
      }
      out.add(MdTablo([for (final h in bas) mdSatir(h)], govde));
      continue;
    }
    final m = _madde.firstMatch(s);
    if (m != null) {
      bitir();
      var isaret = m[2]!, govde = m[3]!;
      isaret = '-*+•'.contains(isaret) ? '•' : '${int.parse(isaret.substring(0, isaret.length - 1))}.';
      final kutu = RegExp(r'^\[([ xX])\]\s+').firstMatch(govde);
      if (kutu != null) {
        isaret = kutu[1] == ' ' ? '☐' : '☑';
        govde = govde.substring(kutu.end);
      }
      final girinti = m[1]!.replaceAll('\t', '    ').length;
      i++;
      // Maddenin girintili devam satırları aynı maddeye aittir.
      while (i < satirlar.length && satirlar[i].trim().isNotEmpty && satirlar[i].startsWith(' ') && _madde.firstMatch(satirlar[i]) == null && _kodBasi.firstMatch(satirlar[i]) == null) {
        govde += '\n${satirlar[i++].trim()}';
      }
      out.add(MdMadde((girinti / 2).floor().clamp(0, 4), isaret, mdSatir(govde)));
      continue;
    }
    paragraf.add(s.trimRight());
    i++;
  }
  bitir();
  return out;
}

/// `$$…$$` ve `\[…\]` kendi satırında düz yazıya döner (kod bloklarına dokunulmaz).
String _blokMatematik(String s) {
  if (!s.contains(r'$$') && !s.contains(r'\[')) return s;
  final parcalar = s.split('```');
  for (var i = 0; i < parcalar.length; i += 2) {
    parcalar[i] = parcalar[i].replaceAllMapped(
        RegExp(r'\$\$(.+?)\$\$|\\\[(.+?)\\\]', dotAll: true), (m) => latexDuz((m[1] ?? m[2] ?? '').replaceAll(RegExp(r'\s*\n\s*'), ' ')).trim());
  }
  return parcalar.join('```');
}

final _satirici = RegExp(
  r'(`+)(.+?)\1(?!`)' // 1-2: kod
  r'|\\\((.+?)\\\)' // 3: \( … \)
  r'|\$(?=\S)([^$\n]+?)(?<=\S)\$(?!\d)' // 4: $…$
  r'|\*\*\*(?=\S)(.+?)(?<=\S)\*\*\*' // 5: kalın italik
  r'|\*\*(?=\S)(.+?)(?<=\S)\*\*(?!\*)' // 6: kalın
  r'|(?<![\w_])__(?=\S)(.+?)(?<=\S)__(?![\w_])' // 7: kalın
  r'|(?<![\w*])\*(?=[^\s*])(.+?)(?<=[^\s*])\*(?![\w*])' // 8: italik
  r'|(?<![\w_])_(?=[^\s_])(.+?)(?<=[^\s_])_(?![\w_])' // 9: italik
  r'|~~(?=\S)(.+?)(?<=\S)~~' // 10
  r'|\[([^\]\n]+)\]\((https?://[^\s)]+)\)' // 11-12: bağlantı
  r'|\\([\\`*_{}\[\]()#+\-.!|~$>])', // 13: kaçış
  dotAll: true,
);

/// Bir satırın (ya da paragrafın) biçimli parçaları.
List<MdParca> mdSatir(String s) {
  final out = <MdParca>[];
  void ekle(MdParca p) {
    if (p.metin.isEmpty) return;
    final son = out.isEmpty ? null : out.last;
    if (son != null && son.kalin == p.kalin && son.italik == p.italik && son.kod == p.kod && son.cizili == p.cizili && son.baglanti == p.baglanti) {
      out[out.length - 1] = MdParca(son.metin + p.metin, kalin: p.kalin, italik: p.italik, kod: p.kod, cizili: p.cizili, baglanti: p.baglanti);
    } else {
      out.add(p);
    }
  }

  void gez(String t, {bool k = false, bool i = false, bool c = false, String? b, int derinlik = 0}) {
    void duz(String x) => ekle(MdParca(x, kalin: k, italik: i, cizili: c, baglanti: b));
    if (derinlik > 6) return duz(t);
    var son = 0;
    for (final m in _satirici.allMatches(t)) {
      if (m.start < son) continue;
      duz(t.substring(son, m.start));
      son = m.end;
      if (m[2] != null) {
        ekle(MdParca(m[2]!.trim().isEmpty ? m[2]! : m[2]!.trim(), kod: true, kalin: k));
      } else if (m[3] != null) {
        duz(latexDuz(m[3]!));
      } else if (m[4] != null) {
        // "$5 … $10" para tutarıdır; matematik ancak matematiğe benziyorsa çevrilir.
        duz(RegExp(r'[\\^_=+<>]|^[a-zA-Z]$').hasMatch(m[4]!) ? latexDuz(m[4]!) : m[0]!);
      } else if (m[5] != null) {
        gez(m[5]!, k: true, i: true, c: c, b: b, derinlik: derinlik + 1);
      } else if (m[6] != null || m[7] != null) {
        gez((m[6] ?? m[7])!, k: true, i: i, c: c, b: b, derinlik: derinlik + 1);
      } else if (m[8] != null || m[9] != null) {
        gez((m[8] ?? m[9])!, k: k, i: true, c: c, b: b, derinlik: derinlik + 1);
      } else if (m[10] != null) {
        gez(m[10]!, k: k, i: i, c: true, b: b, derinlik: derinlik + 1);
      } else if (m[11] != null) {
        gez(m[11]!, k: k, i: i, c: c, b: m[12], derinlik: derinlik + 1);
      } else {
        duz(m[13]!);
      }
    }
    duz(t.substring(son));
  }

  gez(s);
  return out;
}

const _ust = {'0': '⁰', '1': '¹', '2': '²', '3': '³', '4': '⁴', '5': '⁵', '6': '⁶', '7': '⁷', '8': '⁸', '9': '⁹', '+': '⁺', '-': '⁻', '=': '⁼', '(': '⁽', ')': '⁾', 'n': 'ⁿ', 'i': 'ⁱ', 'x': 'ˣ', 'a': 'ᵃ', 'b': 'ᵇ', 'k': 'ᵏ', 'm': 'ᵐ', 't': 'ᵗ'};
const _alt = {'0': '₀', '1': '₁', '2': '₂', '3': '₃', '4': '₄', '5': '₅', '6': '₆', '7': '₇', '8': '₈', '9': '₉', '+': '₊', '-': '₋', '=': '₌', '(': '₍', ')': '₎', 'n': 'ₙ', 'i': 'ᵢ', 'x': 'ₓ', 'a': 'ₐ', 'k': 'ₖ', 'm': 'ₘ', 't': 'ₜ'};
const _komut = {
  'cdot': '·', 'times': '×', 'div': '÷', 'pm': '±', 'mp': '∓', 'leq': '≤', 'le': '≤', 'geq': '≥', 'ge': '≥', 'neq': '≠', 'ne': '≠', 'approx': '≈', //
  'equiv': '≡', 'infty': '∞', 'to': '→', 'rightarrow': '→', 'Rightarrow': '⇒', 'implies': '⇒', 'Leftrightarrow': '⇔', 'iff': '⇔', 'in': '∈',
  'notin': '∉', 'subset': '⊂', 'subseteq': '⊆', 'cup': '∪', 'cap': '∩', 'emptyset': '∅', 'forall': '∀', 'exists': '∃', 'angle': '∠', 'perp': '⊥',
  'parallel': '∥', 'triangle': '△', 'degree': '°', 'circ': '°', 'alpha': 'α', 'beta': 'β', 'gamma': 'γ', 'delta': 'δ', 'Delta': 'Δ', 'epsilon': 'ε',
  'theta': 'θ', 'lambda': 'λ', 'mu': 'μ', 'pi': 'π', 'rho': 'ρ', 'sigma': 'σ', 'Sigma': 'Σ', 'phi': 'φ', 'omega': 'ω', 'Omega': 'Ω', 'sum': '∑',
  'prod': '∏', 'int': '∫', 'lim': 'lim', 'log': 'log', 'ln': 'ln', 'sin': 'sin', 'cos': 'cos', 'tan': 'tan', 'cot': 'cot', 'ldots': '…', 'dots': '…',
  'quad': '  ', 'qquad': '   ', 'left': '', 'right': '', 'displaystyle': '', 'mathbb': '', 'mathrm': '', 'mathbf': '', 'text': '', 'vec': '',
};

/// Basit LaTeX'i okunur düz yazıya çevirir: `\frac{a+1}{2}` → "(a+1)/2", `x^{2}` → "x²".
String latexDuz(String s) {
  var t = s;
  final kume = RegExp(r'\\[dt]?frac\s*\{([^{}]*)\}\s*\{([^{}]*)\}');
  final kok = RegExp(r'\\sqrt\s*(?:\[([^\]]*)\])?\s*\{([^{}]*)\}');
  String parantez(String x) {
    final y = x.trim();
    return RegExp(r'^[\wçğıöşüπθα-ω²³√.,]*$').hasMatch(y) ? y : '($y)';
  }

  String indis(String x, Map<String, String> tablo, String isaret) {
    final y = x.trim();
    if (y == r'\circ') return '°';
    if (y.isNotEmpty && y.split('').every(tablo.containsKey)) return y.split('').map((c) => tablo[c]!).join();
    return '$isaret${parantez(y)}';
  }

  // İçten dışa: her turda en içteki süslü parantez açılır.
  for (var i = 0; i < 12; i++) {
    final once = t;
    t = t
        .replaceAllMapped(RegExp(r'\\(?:text|mathrm|mathbf|mathbb|operatorname|vec|overline)\s*\{([^{}]*)\}'), (m) => m[1]!)
        .replaceAllMapped(RegExp(r'\^\{([^{}]*)\}'), (m) => indis(m[1]!, _ust, '^'))
        .replaceAllMapped(RegExp(r'_\{([^{}]*)\}'), (m) => indis(m[1]!, _alt, '_'))
        .replaceAllMapped(kume, (m) => '${parantez(m[1]!)}/${parantez(m[2]!)}')
        .replaceAllMapped(kok, (m) => '${m[1] == null ? '' : indis(m[1]!, _ust, '')}√${parantez(m[2]!)}');
    if (t == once) break;
  }
  t = t
      .replaceAll(RegExp(r'\^\\circ'), '°')
      .replaceAllMapped(RegExp(r'\^(\w)'), (m) => indis(m[1]!, _ust, '^'))
      .replaceAllMapped(RegExp(r'_(\w)'), (m) => indis(m[1]!, _alt, '_'))
      .replaceAll(RegExp(r'\\[,;:! ]'), ' ')
      .replaceAllMapped(RegExp(r'\\([{}%$&#_])'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r'\\([A-Za-z]+)'), (m) => _komut[m[1]] ?? m[1]!)
      .replaceAll(r'\\', ' ')
      .replaceAll(RegExp('[{}]'), '');
  return t.replaceAll(RegExp(r' {2,}'), ' ').trim();
}

/// Biçimsiz düz yazı (liste önizlemesi, paylaşma için).
String mdDuz(String s) => [
      for (final b in mdCoz(s))
        switch (b) {
          MdParagraf(:final parcalar) || MdBaslik(:final parcalar) || MdAlinti(:final parcalar) => parcalar.map((p) => p.metin).join(),
          MdMadde(:final isaret, :final parcalar) => '$isaret ${parcalar.map((p) => p.metin).join()}',
          MdKod(:final metin) => metin,
          MdTablo(:final basliklar, :final satirlar) => [basliklar, ...satirlar].map((r) => r.map((h) => h.map((p) => p.metin).join()).join(' | ')).join('\n'),
          MdCizgi() => '',
        },
    ].where((x) => x.isNotEmpty).join('\n');
