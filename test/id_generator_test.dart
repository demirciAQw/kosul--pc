import 'package:flutter_test/flutter_test.dart';
import 'package:kocum/core/utils/id_generator.dart';

void main() {
  test('peş peşe üretilen kimlikler tekil ve üretildiği sırada', () {
    const g = UuidV7Generator();
    final l = [for (var i = 0; i < 3000; i++) g.next()];
    expect(l.toSet(), hasLength(l.length));
    expect([...l]..sort(), l);
  });
}
