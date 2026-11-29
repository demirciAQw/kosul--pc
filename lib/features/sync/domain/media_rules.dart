import 'sync_protocol.dart';

/// Kablosuz aktarılabilen dosyalar yalnızca Koçum'un fotoğraflarıdır:
/// "questions|solutions|notes/<yıl>/<ay>/<ad>.<uzantı>". Başka hiçbir yol
/// (ör. "../", mutlak yol, gizli dosya, alt klasör) kabul edilmez; bilgisayar
/// da telefon da yalnızca uygulamanın kendi alanına dokunur.
final _mediaPath = RegExp(r'^(questions|solutions|notes)/\d{4}/\d{2}/[A-Za-z0-9_-]{1,80}(\.[A-Za-z0-9]{1,8})?$');

bool isTransferableMediaPath(String path) => path.length <= 160 && _mediaPath.hasMatch(path);

/// Alıcıda başka yolda zaten bulunan aynı içerik: ağdan istenmez, [from]'dan [to]'ya yerelde kopyalanır.
typedef MediaCopy = ({String from, String to});

/// Alıcı tarafı: gönderenin listesindeki geçerli yollardan alıcıda olmayanlar ya da tutmayanlar.
/// [localSizes]: geçerli yolların alıcıdaki boyutu (dosya yoksa null).
///
/// SHA-256 (v9.24, gönderen özet bildirdiyse):
///  - yol ve boyut tutuyorsa özete de bakılır: [localHashes] (yola göre) farklıysa aynı boyutta FARKLI
///    içerik demektir, istenir (mevcut kural: boyut tutmayınca istenip üzerine yazılır; aynı kural);
///    alıcı özeti hesaplayamadıysa (null) yol+boyut kuralı geçerlidir;
///  - yol yoksa ve aynı özet alıcıda BAŞKA yolda varsa ([pathsByHash]) ağdan istenmez, [copies] ile
///    yerelde kopyalanır (var olan dosya silinmez, üzerine yazılmaz);
///  - yol var ama boyutu tutmuyorsa mevcut kural sürer (istenir; yarım kalmış aktarım ya da değişmiş dosya).
/// Özet bildirmeyen (eski) gönderende bugünkü yol+boyut davranışı aynen sürer.
({List<String> missing, int rejected, List<MediaCopy> copies}) selectMissingMedia(
  List<MediaEntry> offered,
  Map<String, int?> localSizes, {
  Map<String, String?> localHashes = const {},
  Map<String, String> pathsByHash = const {},
}) {
  final missing = <String>[];
  final copies = <MediaCopy>[];
  final seen = <String>{};
  var rejected = 0;
  for (final e in offered) {
    if (!isTransferableMediaPath(e.path) || e.size < 0 || e.size > SyncLimits.photo) {
      rejected++;
      continue;
    }
    if (!seen.add(e.path)) continue;
    final local = localSizes[e.path];
    final sha = e.sha256;
    if (local == e.size) {
      final mine = localHashes[e.path];
      if (sha != null && mine != null && mine != sha) missing.add(e.path);
      continue;
    }
    final other = sha == null || local != null ? null : pathsByHash[sha];
    if (other != null && other != e.path && isTransferableMediaPath(other)) {
      copies.add((from: other, to: e.path));
    } else {
      missing.add(e.path);
    }
  }
  return (missing: missing, rejected: rejected, copies: copies);
}

/// Telefon tarafı: bilgisayarın istediği yollar yalnızca telefonun kendi
/// sunduğu listeden olabilir. Bilgisayar listede olmayan bir dosya isterse
/// (ör. "../ayarlar") o istek yok sayılır.
List<MediaEntry> requestedFromOffer(List<MediaEntry> offered, List<String> requested) {
  final byPath = {for (final e in offered) e.path: e};
  final out = <MediaEntry>[];
  final seen = <String>{};
  for (final path in requested) {
    final e = byPath[path];
    if (e != null && isTransferableMediaPath(path) && seen.add(path)) out.add(e);
  }
  return out;
}
