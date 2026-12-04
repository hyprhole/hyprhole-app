// Drives the real app on a device (Android emulator, iOS simulator) against a fake
// daemon running in the same process, and checks the behaviour that must match the
// PWA: pairing, top bar order, the shared settings, the window frame and fitting
// above the keyboard. Run the same file on both platforms:
//
//   flutter test integration_test -d <device>
//
// No video is streamed (the fake daemon refuses WebRTC), so the app view shows its
// "Reconnecting…" card; the layout around the video is what's checked.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hyprhole/main.dart';
import 'package:hyprhole/screens/recents.dart';
import 'package:hyprhole/screens/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _token = 'test-token';
const _gap = 10.0, _border = 2.0;
const _color = 0xff33ccff;

/// Just enough of hyprholed's HTTP API for the screens under test.
class FakeDaemon {
  late final HttpServer _server;
  final settings = <String, dynamic>{'borders': true, 'fit_keyboard': true};
  final puts = <Map<String, dynamic>>[];
  String? pairedName;

  Uri get url => Uri.parse('http://127.0.0.1:${_server.port}');

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen(_handle);
  }

  Future<void> stop() => _server.close(force: true);

  Map<String, dynamic> get _settingsJson => {
    ...settings,
    'frame': {'gap': _gap, 'border': _border, 'color': '#33ccffff'},
  };

  Future<void> _handle(HttpRequest req) async {
    step('1');
    final res = req.response;
    step('2');
    final authed = req.headers.value('authorization') == 'Bearer $_token';
    Future<void> json(Object body, [int code = 200]) async {
      res.statusCode = code;
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode(body));
      await res.close();
    }

    step('3');
    final body = req.method == 'GET'
        ? null
        : jsonDecode(await utf8.decodeStream(req).then((s) => s.isEmpty ? 'null' : s));
    switch ((req.method, req.uri.path)) {
      case ('GET', '/api/status'):
        return json({'host': 'Test desktop', 'paired': authed});
      case ('POST', '/api/pair/start'):
        pairedName = (body as Map)['name'] as String;
        return json({'pair_id': 'p1'});
      case ('POST', '/api/pair/finish'):
        res.headers.add('set-cookie', 'hyprhole_token=$_token; HttpOnly; SameSite=Strict; Path=/');
        return json({'ok': true});
    }
    if (!authed) return json({'error': 'not paired'}, 401);
    switch ((req.method, req.uri.path)) {
      case ('GET', '/api/events'):
        res.headers.contentType = ContentType('text', 'event-stream');
        res.bufferOutput = false;
        res.write(
          'event: windows\ndata: ${jsonEncode([
            {'addr': '0xabc', 'title': 'Test window', 'class': 'test', 'workspace': 2, 'on_phone': false},
          ])}\n\n',
        );
        await res.flush();
        return; // kept open, like the real event stream
      case ('GET', '/api/settings'):
        return json(_settingsJson);
      case ('PUT', '/api/settings'):
        puts.add(Map<String, dynamic>.from(body as Map));
        settings.addAll(puts.last);
        return json(_settingsJson);
      case ('GET', '/api/apps'):
        return json([]);
      case ('POST', '/api/session'):
        return json({'error': 'no video in this test'}, 503);
    }
    res.statusCode = 404;
    step('4');
    await res.close();
  }
}

void step(String m) => debugPrint('STEP ${DateTime.now().toIso8601String().substring(11, 23)} $m');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late FakeDaemon daemon;

  setUp(() async {
    step('setUp');
    daemon = FakeDaemon();
    step('5');
    await daemon.start();
    (await SharedPreferences.getInstance()).clear();
    step('6');
    await const FlutterSecureStorage().deleteAll();
  });
  tearDown(() async {
    step('tearDown');
    await daemon.stop();
    step('tearDown done');
  });

  /// Pumps until [finder] shows up (real network and platform calls take real time).
  Future<void> waitFor(WidgetTester tester, Finder finder, {int seconds = 15}) async {
    for (var i = 0; i < seconds * 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (finder.evaluate().isNotEmpty) return;
    }
    fail('timed out waiting for $finder');
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('same behaviour as the PWA', (tester) async {
    step('7');
    final state = AppState();
    step('8');
    await tester.pumpWidget(HyprholeApp(state: state..load()));

    // Connect and pair.
    step('9');
    await waitFor(tester, find.text('Connect'));
    step('10');
    await tester.enterText(find.byType(TextField), daemon.url.toString());
    step('11');
    await tester.tap(find.text('Connect'));
    step('12');
    await waitFor(tester, find.text('Connect to Test desktop'));
    step('13');
    await tester.tap(find.text('Pair'));
    step('14');
    await waitFor(tester, find.text('Confirm'));
    step('15');
    expect(daemon.pairedName, Platform.isIOS ? 'iPhone' : 'Android phone');
    step('16');
    await tester.enterText(find.byType(TextField).last, '123456');
    step('17');
    await tester.tap(find.text('Confirm'));

    // Windows: the desktop's windows, the gear in the top bar and the Apps dock at the bottom.
    step('18');
    await waitFor(tester, find.text('Test window'));
    step('19');
    final apps = tester.getCenter(find.text('Apps'));
    step('20');
    final gear = tester.getCenter(find.byTooltip('Settings'));
    step('21');
    expect(apps.dy, greaterThan(gear.dy), reason: 'Apps sits below Settings, in the thumb zone');

    // Settings come from the daemon and changes go back to it.
    step('22');
    await tester.tap(find.byTooltip('Settings'));
    step('23');
    await waitFor(tester, find.text('Window borders'));
    step('24');
    Switch tile(String title) =>
        tester.widget<Switch>(find.descendant(of: find.widgetWithText(InkWell, title), matching: find.byType(Switch)));
    step('25');
    expect(tile('Window borders').value, isTrue);
    step('26');
    expect(tile('Fit above keyboard').value, isTrue);
    step('27');
    await tester.tap(find.text('Window borders'));
    step('28');
    await settle(tester);
    step('29');
    expect(daemon.puts.last, {'borders': false});
    step('30');
    expect(tile('Window borders').value, isFalse);
    step('31');
    await tester.tap(find.text('Window borders'));
    step('32');
    await settle(tester);
    step('33');
    expect(daemon.puts.last, {'borders': true});

    // A change made elsewhere (the PWA) shows up when Settings is opened again.
    step('34');
    await tester.pageBack();
    step('35');
    await settle(tester);
    step('36');
    daemon.settings['fit_keyboard'] = false;
    step('37');
    await tester.tap(find.byTooltip('Settings'));
    step('38');
    await settle(tester);
    step('39');
    expect(tile('Fit above keyboard').value, isFalse, reason: 'settings are re-read from the desktop');
    step('40');
    await tester.tap(find.text('Fit above keyboard'));
    step('41');
    await settle(tester);
    step('42');
    expect(daemon.puts.last, {'fit_keyboard': true});
    step('43');
    await tester.pageBack();
    step('44');
    await settle(tester);

    // App view: the desktop's gap and border colour frame the window.
    step('45');
    final session = state.session!;
    step('46');
    pushAppView(tester.element(find.byType(RecentsScreen)), session);
    step('47');
    await waitFor(tester, find.byType(RTCVideoView));
    step('48');
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    const f = _gap + _border;
    step('49');
    final frame = find.byWidgetPredicate(
      (w) =>
          w is DecoratedBox &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).border == Border.all(color: const Color(_color), width: _border),
    );
    step('50');
    expect(frame, findsOneWidget, reason: 'frame in the desktop border colour');
    step('51');
    expect(tester.getRect(frame), Rect.fromLTRB(_gap, _gap, screen.width - _gap, screen.height - _gap));
    Rect video() => tester.getRect(find.byType(RTCVideoView));
    step('52');
    expect(video(), Rect.fromLTRB(f, f, screen.width - f, screen.height - f));

    // Fit above keyboard (on): the window ends above the key row and the keyboard.
    const kbd = 300.0;
    step('53');
    await tester.tap(find.byIcon(Icons.keyboard));
    step('54');
    tester.view.viewInsets = FakeViewPadding(bottom: kbd * tester.view.devicePixelRatio);
    step('55');
    addTearDown(tester.view.resetViewInsets);
    step('56');
    await settle(tester);
    step('57');
    final keyRow = tester.getRect(find.text('Esc'));
    step('58');
    expect(video().bottom, moreOrLessEquals(screen.height - kbd - 52 - f, epsilon: 0.5));
    step('59');
    expect(keyRow.bottom, lessThanOrEqualTo(screen.height - kbd + 0.5));

    // Fit above keyboard (off): the keyboard covers the window; the key row sits on the keyboard.
    step('60');
    await session.updateSettings({'fit_keyboard': false});
    step('61');
    await settle(tester);
    step('62');
    expect(video().bottom, moreOrLessEquals(screen.height - f, epsilon: 0.5));
    step('63');
    expect(tester.getRect(find.text('Esc')).bottom, lessThanOrEqualTo(screen.height - kbd + 0.5));
    step('64');
    expect(tester.getRect(find.text('Esc')).top, greaterThan(screen.height - kbd - 52 - 0.5));

    // Window borders off: no frame, the window fills the screen.
    step('65');
    await session.updateSettings({'borders': false});
    step('66');
    await settle(tester);
    step('67');
    expect(frame, findsNothing);
    step('68');
    expect(video().left, 0);
    step('69');
    expect(video().width, moreOrLessEquals(screen.width, epsilon: 0.5));

    step('70');
    tester.view.resetViewInsets();
    step('71');
    await settle(tester);
    // Leave the app view so the session shuts down cleanly.
    SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
  });
}
