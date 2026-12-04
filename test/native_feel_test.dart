import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyprhole/input.dart';
import 'package:hyprhole/models.dart';
import 'package:hyprhole/system.dart';

void main() {
  group('TouchIds', () {
    test('gives the lowest free id and reuses it after up', () {
      final ids = TouchIds();
      expect(ids.down(100), 0);
      expect(ids.down(101), 1);
      expect(ids.down(102), 2);
      expect(ids.up(101), 1);
      expect(ids[101], isNull);
      expect(ids.down(103), 1);
      expect(ids[102], 2);
    });

    test('at most 10 fingers', () {
      final ids = TouchIds();
      for (var p = 0; p < TouchIds.max; p++) {
        expect(ids.down(p), p);
      }
      expect(ids.down(99), isNull);
      expect(ids.up(99), isNull);
    });
  });

  test('touch setting defaults to on', () {
    expect(PhoneSettings.fromJson({}).touch, isTrue);
    expect(PhoneSettings.fromJson({'touch': false}).touch, isFalse);
  });

  test('chrome message', () {
    final c = WindowChrome.fromJson({'t': 'chrome', 'top': '#1e1e2e', 'bottom': '#11111b'})!;
    expect(c.top, 0xff1e1e2e);
    expect(c.bottom, 0xff11111b);
    expect(WindowChrome.fromJson({'top': '#1e1e2e'}), isNull);
  });

  test('notify message', () {
    final n = DesktopNotification.fromJson(
        {'t': 'notify', 'id': 42, 'app': 'Slack', 'title': 'Hi', 'body': 'there', 'addr': '0x55aa'});
    expect([n.id, n.app, n.title, n.body, n.addr], [42, 'Slack', 'Hi', 'there', '0x55aa']);
    expect(DesktopNotification.fromJson({'t': 'notify', 'id': 1, 'addr': null}).addr, isNull);
  });

  test('bar icons are light on dark colours and dark on light ones', () {
    final dark = barStyle(0xff1e1e2e, 0xff11111b);
    expect(dark.statusBarIconBrightness, Brightness.light);
    expect(dark.systemNavigationBarIconBrightness, Brightness.light);
    expect(dark.statusBarBrightness, Brightness.dark);
    final mixed = barStyle(0xffffffff, 0xff000000);
    expect(mixed.statusBarIconBrightness, Brightness.dark);
    expect(mixed.systemNavigationBarIconBrightness, Brightness.light);
  });

  test('quick actions for the first 4 windows', () {
    WindowInfo w(String addr, String title) =>
        WindowInfo(addr: addr, title: title, cls: 'kitty', workspace: '1', onPhone: false);
    final items = shortcutsFor([w('0x1', 'One'), w('0x2', ''), w('0x3', 'c'), w('0x4', 'd'), w('0x5', 'e')]);
    expect(items.map((i) => i.type), ['open:0x1', 'open:0x2', 'open:0x3', 'open:0x4']);
    expect(items[1].localizedTitle, 'kitty');
  });
}
