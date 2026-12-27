import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/features/koc/domain/exif_yonu.dart';

void main() {
  List<int> jpeg(int yon, {bool kucuk = false}) {
    List<int> u16(int v) => kucuk ? [v & 255, v >> 8] : [v >> 8, v & 255];
    List<int> u32(int v) => kucuk ? [...u16(v & 0xFFFF), ...u16(v >> 16)] : [...u16(v >> 16), ...u16(v & 0xFFFF)];
    final tiff = [
      ...(kucuk ? [0x49, 0x49] : [0x4D, 0x4D]), ...u16(42), ...u32(8),
      ...u16(1), ...u16(0x0112), ...u16(3), ...u32(1), ...u16(yon), 0, 0, 0, 0, 0, 0,
    ];
    final e = [0x45, 0x78, 0x69, 0x66, 0, 0, ...tiff];
    return [0xFF, 0xD8, 0xFF, 0xE0, 0, 4, 1, 2, 0xFF, 0xE1, (e.length + 2) >> 8, (e.length + 2) & 255, ...e, 0xFF, 0xDA, 0, 2];
  }

  test('EXIF yönü iki bayt sırasında da okunur; yoksa ya da dosya bozuksa düz sayılır', () {
    for (final y in [1, 3, 6, 8]) {
      expect(exifYonu(jpeg(y)), y);
      expect(exifYonu(jpeg(y, kucuk: true)), y);
    }
    expect(exifYonu(const [0xFF, 0xD8, 0xFF, 0xDA, 0, 2]), 1);
    expect(exifYonu(jpeg(6).sublist(0, 30)), 1);
    expect(exifYonu(const [0x89, 0x50]), 1);
    expect(exifYonu(const []), 1);
  });
}
