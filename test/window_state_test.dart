import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:holychords_parser/services/window_state.dart';

void main() {
  group('Восстановление геометрии окна', () {
    const primary = Rect.fromLTWH(0, 0, 1920, 1080);

    test('нормальная рамка сохраняется без изменений', () {
      const r = Rect.fromLTWH(100, 80, 1120, 760);
      expect(fitWindowRect(r, [primary]), r);
    });

    test('слишком маленький размер поднимается до минимального', () {
      const r = Rect.fromLTWH(100, 80, 300, 200);
      final out = fitWindowRect(r, [primary]);
      expect(out.width, windowMinSize.width);
      expect(out.height, windowMinSize.height);
    });

    test('окно за правым краем возвращается на экран', () {
      const r = Rect.fromLTWH(3000, 80, 1120, 760);
      final out = fitWindowRect(r, [primary]);
      expect(out.right, lessThanOrEqualTo(primary.right));
      expect(out.left, greaterThanOrEqualTo(primary.left));
      expect(out.width, 1120);
    });

    test('окно ниже экрана поднимается целиком на экран', () {
      const r = Rect.fromLTWH(100, 2000, 1120, 760);
      final out = fitWindowRect(r, [primary]);
      expect(out.bottom, lessThanOrEqualTo(primary.bottom));
      expect(out.top, greaterThanOrEqualTo(primary.top));
    });

    test('целиком выше экрана — прижимается к верхнему краю', () {
      const r = Rect.fromLTWH(100, -3000, 1120, 760);
      final out = fitWindowRect(r, [primary]);
      expect(out.top, primary.top);
      expect(out.left, 100);
    });

    test('окно больше экрана ужимается по экрану', () {
      const r = Rect.fromLTWH(0, 0, 3000, 2000);
      final out = fitWindowRect(r, [primary]);
      expect(out.width, primary.width);
      expect(out.height, primary.height);
    });

    test('второй монитор слева: отрицательные координаты сохраняются', () {
      const left = Rect.fromLTWH(-1920, 0, 1920, 1080);
      const r = Rect.fromLTWH(-1500, 100, 1120, 760);
      final out = fitWindowRect(r, [primary, left]);
      expect(out, r);
    });

    test('без списка экранов размеры остаются, но не меньше минимума', () {
      const r = Rect.fromLTWH(50, 60, 500, 400);
      final out = fitWindowRect(r, const []);
      expect(out.left, 50);
      expect(out.top, 60);
      expect(out.width, windowMinSize.width);
      expect(out.height, windowMinSize.height);
    });
  });
}
