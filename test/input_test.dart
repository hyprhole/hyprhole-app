import 'package:flutter_test/flutter_test.dart';
import 'package:hyprhole/input.dart';

void main() {
  group('normalise', () {
    test('maps corners of a letterboxed video', () {
      // 400x800 box, 400x400 video → content is 400x400, centred vertically.
      final top = normalise(0, 200, 400, 800, 400, 400);
      expect(top.x, 0);
      expect(top.y, 0);
      final mid = normalise(200, 400, 400, 800, 400, 400);
      expect(mid.x, closeTo(0.5, 1e-9));
      expect(mid.y, closeTo(0.5, 1e-9));
      expect(normalise(10, 10, 400, 800, 400, 400).inside, isFalse);
      expect(mid.w, 400);
    });

    test('falls back to the box before the first frame', () {
      final p = normalise(100, 400, 200, 800, 0, 0);
      expect(p.x, 0.5);
      expect(p.y, 0.5);
    });
  });

  group('KbdDiff', () {
    String typed(String s) => KbdDiff.sentinel + s;

    test('appends typed text', () {
      final d = KbdDiff();
      var r = d.onInput(typed('h'), composing: false);
      expect([r.backspaces, r.text], [0, 'h']);
      r = d.onInput(typed('hi'), composing: false);
      expect([r.backspaces, r.text], [0, 'i']);
    });

    test('autocorrect replaces the word with backspaces + text', () {
      final d = KbdDiff();
      d.onInput(typed('teh'), composing: true);
      final r = d.onInput(typed('the'), composing: true);
      expect(r.backspaces, 2);
      expect(r.text, 'he');
    });

    test('backspace on empty input eats the sentinel', () {
      final d = KbdDiff();
      final r = d.onInput(KbdDiff.sentinel.substring(1), composing: false);
      expect(r.backspaces, 1);
      expect(r.text, '');
      expect(r.reset, isTrue);
    });

    test('only a used-up sentinel needs an immediate reset', () {
      final d = KbdDiff();
      expect(d.onInput(typed('a '), composing: false).urgent, isFalse);
      expect(KbdDiff().onInput(KbdDiff.sentinel.substring(1), composing: false).urgent, isTrue);
    });

    test('resets after a space when not composing', () {
      final d = KbdDiff();
      expect(d.onInput(typed('a '), composing: false).reset, isTrue);
      expect(d.onInput(typed('a '), composing: true).reset, isFalse);
    });

    test('an emoji is one backspace', () {
      final d = KbdDiff();
      d.onInput(typed('x😀'), composing: false);
      final r = d.onInput(typed('x'), composing: false);
      expect(r.backspaces, 1);
    });
  });

  test('parseSse splits events and skips keep-alives', () async {
    final lines = Stream.fromIterable([
      ':keep-alive',
      'event: windows',
      'data: [1,',
      'data: 2]',
      '',
      'data: x',
      '',
    ]);
    final evs = await parseSse(lines).toList();
    expect(evs.map((e) => '${e.event}=${e.data}'), ['windows=[1,\n2]', 'message=x']);
  });

  test('tokenFromSetCookie', () {
    expect(
      tokenFromSetCookie('hyprhole_token=abc123; Path=/; HttpOnly; SameSite=Strict; Max-Age=315360000'),
      'abc123',
    );
    expect(tokenFromSetCookie(null), isNull);
  });

  test('parseServer adds scheme and default port', () {
    expect(parseServer('192.168.1.20').toString(), 'http://192.168.1.20:7878');
    expect(parseServer('https://pc.tail.ts.net/').toString(), 'https://pc.tail.ts.net');
    expect(parseServer('http://pc:9000').toString(), 'http://pc:9000');
    expect(parseServer('  '), isNull);
    expect(parseServer('ftp://x'), isNull);
  });
}
