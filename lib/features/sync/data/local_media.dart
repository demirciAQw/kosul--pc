import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../domain/media_rules.dart';
import '../domain/sync_crypto.dart';
import '../domain/sync_protocol.dart';

/// Fotoğraf özeti önbelleği: (mutlak yol, değişme zamanı, boyut) aynıysa SHA-256 yeniden
/// hesaplanmaz; her eşitlemede bütün fotoğraflar yeniden okunmaz. Bellekte tutulur; [file]
/// verilirse küçük bir JSON dosyasında kalıcıdır (veritabanı DIŞI: yedeğe ve eşitlemeye girmez).
/// Bozuk/eksik dosya sessizce yok sayılır (özetler yeniden hesaplanır); fotoğrafa asla dokunulmaz.
class MediaHashCache {
  MediaHashCache({this.file});

  final File? file;
  final _map = <String, ({int mtimeMs, int size, String sha})>{};
  final _seen = <String>{};
  bool _loaded = false;
  bool _dirty = false;
  bool _pruned = false;

  /// Bu süreçte dosya okunarak hesaplanan özet sayısı (testler önbellek isabetini buradan görür).
  int computed = 0;

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    final f = file;
    if (f == null) return;
    try {
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString());
      final e = j is Map ? j['e'] : null;
      if (e is! Map) return;
      for (final entry in e.entries) {
        final v = entry.value;
        if (entry.key is String && v is List && v.length == 3 && v[0] is int && v[1] is int && v[2] is String) {
          if (isValidSha256(v[2] as String)) {
            _map[entry.key as String] = (mtimeMs: v[0] as int, size: v[1] as int, sha: v[2] as String);
          }
        }
      }
    } on Object {
      // Bozuk önbellek: boş başlanır.
    }
  }

  /// [target] dosyasının SHA-256 özeti; dosya yoksa null.
  Future<String?> shaOf(File target) async {
    await _load();
    final stat = await target.stat();
    if (stat.type != FileSystemEntityType.file) return null;
    final key = target.path;
    final mtime = stat.modified.millisecondsSinceEpoch;
    final hit = _map[key];
    if (hit != null && hit.mtimeMs == mtime && hit.size == stat.size) {
      _seen.add(key);
      return hit.sha;
    }
    final hash = StreamingSha256();
    var n = 0;
    await for (final chunk in target.openRead()) {
      hash.add(chunk);
      n += chunk.length;
    }
    computed++;
    final sha = hash.close();
    // Okurken dosya değiştiyse önbelleğe yazılmaz (yanlış özet kalmasın).
    final after = await target.stat();
    if (n == stat.size && after.size == stat.size && after.modified.millisecondsSinceEpoch == mtime) {
      _map[key] = (mtimeMs: mtime, size: n, sha: sha);
      _seen.add(key);
      _dirty = true;
    }
    return sha;
  }

  /// Önbelleğe GİRMEDEN dosyanın özeti (geçici dosyalar için); dosya yoksa null.
  static Future<String?> hashFile(File target) async {
    if (await FileSystemEntity.type(target.path, followLinks: false) != FileSystemEntityType.file) return null;
    final hash = StreamingSha256();
    await for (final chunk in target.openRead()) {
      hash.add(chunk);
    }
    return hash.close();
  }

  /// Kalıcı dosyaya yazar (yalnızca değiştiyse). Artık var olmayan dosyaların kayıtları atılır.
  Future<void> save() async {
    final f = file;
    if (f == null || !_dirty) return;
    // Budama süreç başına BİR kez (her kayıtta tüm kayıtlara stat atılmasın).
    if (!_pruned) {
      _pruned = true;
      for (final key in _map.keys.toList()) {
        if (!_seen.contains(key) && await FileSystemEntity.type(key, followLinks: false) != FileSystemEntityType.file) {
          _map.remove(key);
        }
      }
    }
    try {
      await f.parent.create(recursive: true);
      final temp = File('${f.path}.yaziliyor');
      await temp.writeAsString(
        jsonEncode({
          'v': 1,
          'e': {for (final e in _map.entries) e.key: [e.value.mtimeMs, e.value.size, e.value.sha]},
        }),
        flush: true,
      );
      await temp.rename(f.path);
      _dirty = false;
    } on FileSystemException {
      // Yazılamazsa bir sonraki sefer yeniden hesaplanır.
    }
  }
}

/// Bir cihazın fotoğraf kökü üzerinde özet/yol işlemleri (alıcı ve gönderen ortak kullanır).
/// Yalnızca `questions|solutions|notes/yyyy/mm/ad.uzantı` yollarına bakar (`isTransferableMediaPath`).
class LocalMedia {
  LocalMedia(this.root, {MediaHashCache? cache}) : cache = cache ?? MediaHashCache();

  /// Yol çözücüden kök: `resolve('questions')`in üst klasörü.
  factory LocalMedia.fromResolver(File Function(String path) resolve, {MediaHashCache? cache}) =>
      LocalMedia(Directory(resolve('questions').parent.path), cache: cache);

  final Directory root;
  final MediaHashCache cache;

  File file(String path) => File(p.joinAll([root.path, ...p.posix.split(path)]));

  Future<String?> shaOfPath(String path) => cache.shaOf(file(path));

  /// Dosya varsa boyutu ve özetiyle bir giriş; yoksa null.
  Future<MediaEntry?> entry(String path) async {
    final f = file(path);
    final stat = await f.stat();
    if (stat.type != FileSystemEntityType.file) return null;
    return MediaEntry(path, stat.size, sha256: await cache.shaOf(f));
  }

  Map<int, List<String>>? _sizeIndex;

  /// Köktaki geçerli fotoğraf yolları boyuta göre (yalnız stat; içerik okunmaz). Çağrı başına bir kez.
  Future<Map<int, List<String>>> _bySize() async {
    final known = _sizeIndex;
    if (known != null) return known;
    final index = <int, List<String>>{};
    if (await root.exists()) {
      try {
        await for (final e in root.list(recursive: true, followLinks: false)) {
          if (e is! File) continue;
          final rel = p.posix.joinAll(p.split(p.relative(e.path, from: root.path)));
          if (!isTransferableMediaPath(rel)) continue;
          final stat = await e.stat();
          if (stat.type == FileSystemEntityType.file) (index[stat.size] ??= []).add(rel);
        }
      } on FileSystemException {
        // Okunamayan klasör: bulunanlarla devam.
      }
    }
    return _sizeIndex = index;
  }

  /// Dizin önbelleğini düşürür (uzun ömürlü kullanımda bir kez; yeni dosya için [noteAdded] yeter).
  void invalidateIndex() => _sizeIndex = null;

  /// Yeni yazılan dosyayı (varsa) boyut dizinine ekler: her dosyada yeniden tarama (N²) olmasın.
  void noteAdded(String path, int size) {
    final index = _sizeIndex;
    if (index == null) return;
    final list = (index[size] ??= <String>[]);
    if (!list.contains(path)) list.add(path);
  }

  /// [target]'a giden yolun var olan en yakın üst klasörü (bağlantılar çözülerek) kökün içinde mi?
  /// Klasörler OLUŞTURULMADAN önce çağrılır: symlink'li bir üst klasör kök dışına klasör açtırmasın.
  Future<bool> insideRootBeforeCreate(File target) async {
    try {
      final rootPath = await root.resolveSymbolicLinks();
      var dir = target.parent.path;
      while (await FileSystemEntity.type(dir, followLinks: false) == FileSystemEntityType.notFound) {
        final up = p.dirname(dir);
        if (up == dir) return false;
        dir = up;
      }
      final resolved = await Directory(dir).resolveSymbolicLinks();
      return resolved == rootPath || p.isWithin(rootPath, resolved);
    } on FileSystemException {
      return false;
    }
  }

  /// Üzerine yazılacak [path] dosyasının içeriği [newSha]'dan farklıysa (ya da [newSha] bilinmiyorsa)
  /// eski dosyayı aynı klasörde `ad.<özetin ilk 8 hanesi>.eski.<uzantı>` olarak saklar (silme yok).
  /// [copy] true ise kopyalar (hedef yerinde kalır; indirme yarıda kalırsa dosya kaybolmaz), değilse
  /// yeniden adlandırır. Bu ad yol kuralına UYMAZ (iki nokta), yani aktarım listesine girmez.
  /// Aynı ad zaten varsa dokunulmaz (aynı içerik saklı). Dönüş: saklandı mı.
  Future<bool> preserveOld(String path, {String? newSha, bool copy = false}) async {
    final f = file(path);
    if (await FileSystemEntity.type(f.path, followLinks: false) != FileSystemEntityType.file) return false;
    final old = await cache.shaOf(f);
    if (old == null || old == newSha) return false;
    final ext = p.extension(f.path);
    final keep = File('${f.path.substring(0, f.path.length - ext.length)}.${old.substring(0, 8)}.eski$ext');
    if (await FileSystemEntity.type(keep.path, followLinks: false) != FileSystemEntityType.notFound) return false;
    try {
      if (copy) {
        await f.copy(keep.path);
      } else {
        await f.rename(keep.path);
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }

  /// [wanted]: özet → boyut. Aynı boyutlu yerel dosyaların özeti (önbellekten) bakılarak, özeti
  /// tutan BİR yerel yol bulunur. Yalnızca gerçek dosyalar; bağlantılar (symlink) sayılmaz.
  Future<Map<String, String>> findByHash(Map<String, int> wanted, {Set<String> exclude = const {}}) async {
    if (wanted.isEmpty) return const {};
    final index = await _bySize();
    final out = <String, String>{};
    for (final w in wanted.entries) {
      final candidates = index[w.value] ?? const <String>[];
      for (final path in candidates.take(256)) {
        if (exclude.contains(path)) continue;
        final f = file(path);
        if (await FileSystemEntity.isLink(f.path)) continue;
        if (await cache.shaOf(f) == w.key) {
          out[w.key] = path;
          break;
        }
      }
    }
    return out;
  }

  /// [from] dosyasını [to] yoluna kopyalar. Hedef zaten varsa (dosya ya da bağlantı) HİÇBİR ŞEY yapılmaz
  /// (var olan fotoğraf asla üzerine yazılmaz). Kopya, beklenen özetle doğrulanmadan yerine konmaz.
  /// [ensureInside]: hedef klasör kök içinde mi denetimi (symlink kaçışı); hata fırlatabilir.
  Future<bool> copy(String from, String to, {required String sha, Future<void> Function(File target)? ensureInside}) async {
    final source = file(from), target = file(to);
    if (await FileSystemEntity.type(target.path, followLinks: false) != FileSystemEntityType.notFound) return false;
    if (await FileSystemEntity.type(source.path, followLinks: false) != FileSystemEntityType.file) return false;
    final temp = File('${target.path}.${toHex(randomBytes(Random.secure(), 6))}.kopya');
    try {
      // Klasör açılmadan ÖNCE: symlink ile kök dışına klasör açılmasın.
      if (!await insideRootBeforeCreate(target)) return false;
      await target.parent.create(recursive: true);
      if (ensureInside != null) await ensureInside(target);
      await source.copy(temp.path);
      if (await MediaHashCache.hashFile(temp) != sha) return false;
      // Aradan biri hedefi yazdıysa üzerine yazılmaz.
      if (await FileSystemEntity.type(target.path, followLinks: false) != FileSystemEntityType.notFound) return false;
      await temp.rename(target.path);
      noteAdded(to, (await target.stat()).size);
      return true;
    } on FileSystemException {
      return false;
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }
}
