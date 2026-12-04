import 'package:flutter_test/flutter_test.dart';
import 'package:hyprhole/models.dart';

void main() {
  test('settings from /api/settings', () {
    final s = PhoneSettings.fromJson({
      'borders': true,
      'fit_keyboard': false,
      'frame': {'gap': 10, 'border': 2, 'color': '#e68e0dff'},
    });
    expect(s.borders, isTrue);
    expect(s.fitKeyboard, isFalse);
    expect(s.inset, 12);
    expect(s.color, 0xffe68e0d);
  });

  test('borders off means no frame inset', () {
    final s = PhoneSettings.fromJson({'borders': false, 'fit_keyboard': true, 'frame': {'gap': 10, 'border': 2}});
    expect(s.inset, 0);
  });

  test('css colours', () {
    expect(cssColor('#595959aa'), 0xaa595959);
    expect(cssColor('#e68e0d'), 0xffe68e0d);
    expect(cssColor('rgb(1,2,3)'), isNull);
  });
}
