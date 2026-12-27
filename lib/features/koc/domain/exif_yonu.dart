/// JPEG başlığındaki EXIF yönü (saf Dart): 1 düz, 3/6/8 döndürülmüş, 2/4/5/7 ayna. Bilgi yoksa 1.
library;

int exifYonu(List<int> b) {
  int u16(int i, bool kucuk) => i + 1 >= b.length ? 0 : (kucuk ? b[i] | b[i + 1] << 8 : b[i] << 8 | b[i + 1]);
  int u32(int i, bool kucuk) => kucuk ? u16(i, true) | u16(i + 2, true) << 16 : u16(i, false) << 16 | u16(i + 2, false);
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return 1;
  var i = 2;
  while (i + 4 <= b.length && b[i] == 0xFF) {
    final isaret = b[i + 1], boy = u16(i + 2, false);
    if (isaret == 0xDA || boy < 2) return 1;
    final e = i + 4;
    if (isaret == 0xE1 && e + 14 <= b.length && b[e] == 0x45 && b[e + 1] == 0x78 && b[e + 2] == 0x69 && b[e + 3] == 0x66) {
      final t = e + 6;
      final kucuk = b[t] == 0x49;
      final ifd = t + u32(t + 4, kucuk);
      final n = u16(ifd, kucuk);
      for (var k = 0; k < n; k++) {
        final g = ifd + 2 + k * 12;
        if (g + 12 > b.length) return 1;
        if (u16(g, kucuk) == 0x0112) {
          final y = u16(g + 8, kucuk);
          return y >= 1 && y <= 8 ? y : 1;
        }
      }
      return 1;
    }
    i += 2 + boy;
  }
  return 1;
}
