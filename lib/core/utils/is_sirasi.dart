/// Aynı işin üst üste binen çağrılarını sıraya koyar: ikincisi birincisi bitince başlar, böylece eski
/// veriyle hesaplanmış bir planlama yenisinin üstüne yazılmaz.
class IsSirasi {
  Future<void> _son = Future.value();

  Future<void> ekle(Future<void> Function() is_) {
    final f = _son.then((_) => is_());
    _son = f.catchError((Object _) {});
    return f;
  }
}
