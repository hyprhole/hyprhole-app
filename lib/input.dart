// Pure input helpers: video coordinate mapping, typed-text diffing and SSE parsing.
// Kept free of Flutter widgets so they can be unit tested.

import 'dart:async';
import 'dart:math' as math;

/// A point normalised to the video content (0..1 on both axes when inside it),
/// plus the on-screen size of the content, used to normalise scroll deltas.
class NormPoint {
  const NormPoint(this.x, this.y, this.w, this.h);
  final double x;
  final double y;
  final double w;
  final double h;

  bool get inside => x >= 0 && x <= 1 && y >= 0 && y <= 1;
}

/// Maps a point in a box of [box] size to normalised coordinates over a video of
/// [videoW] x [videoH] drawn with "contain" fit (letterboxed, centred).
NormPoint normalise(double px, double py, double boxW, double boxH, int videoW, int videoH) {
  final vw = videoW > 0 ? videoW.toDouble() : boxW;
  final vh = videoH > 0 ? videoH.toDouble() : boxH;
  final s = math.min(boxW / vw, boxH / vh);
  final w = vw * s, h = vh * s;
  final ox = (boxW - w) / 2, oy = (boxH - h) / 2;
  return NormPoint((px - ox) / w, (py - oy) / h, w, h);
}

/// Gives each finger on the screen the small touch id sent in `touch` messages:
/// the lowest free one, reused after `up`. At most [max] fingers.
class TouchIds {
  static const max = 10;
  final Map<int, int> _ids = {}; // pointer → id

  /// The id of a finger that is down, or null.
  int? operator [](int pointer) => _ids[pointer];

  Iterable<int> get pointers => _ids.keys;

  /// A new finger: its id, or null when [max] fingers are already down.
  int? down(int pointer) {
    for (var id = 0; id < max; id++) {
      if (!_ids.containsValue(id)) return _ids[pointer] = id;
    }
    return null;
  }

  /// The finger lifted: its id, now free again.
  int? up(int pointer) => _ids.remove(pointer);
}

/// What one change of the hidden text field turns into.
class KbdDelta {
  const KbdDelta(this.backspaces, this.text, this.reset, {this.urgent = false});
  final int backspaces;
  final String text;

  /// The field should be reset to just the sentinel.
  final bool reset;

  /// The reset can't wait: the sentinel is being used up by backspaces. Other
  /// resets should wait for a pause in typing, or keys typed meanwhile are lost.
  final bool urgent;
}

/// Diffs the hidden text field against what was already typed on the desktop.
///
/// The field holds a run of zero-width spaces (the sentinel) so a backspace on
/// "empty" input is still observable, and the typed text is compared with what was
/// sent before, which also covers IME composition and autocorrect replacing the
/// current word. Same algorithm as the web client, but counting characters
/// (runes) so emoji are deleted with one backspace.
class KbdDiff {
  static const zw = '​';
  static const sentinel = '$zw$zw$zw$zw$zw$zw$zw$zw';

  List<int> _shadow = const [];

  void reset() => _shadow = const [];

  KbdDelta onInput(String value, {required bool composing}) {
    final runes = value.runes.toList();
    final zwRune = zw.runes.first;
    var lead = 0;
    while (lead < runes.length && runes[lead] == zwRune) {
      lead++;
    }
    final lostSentinel = sentinel.length - lead;
    final cur = runes.sublist(lead).where((r) => r != zwRune).toList();
    var p = 0;
    while (p < _shadow.length && p < cur.length && _shadow[p] == cur[p]) {
      p++;
    }
    final bs = _shadow.length - p + ((_shadow.isEmpty || p == 0) ? (lostSentinel > 0 ? lostSentinel : 0) : 0);
    final text = String.fromCharCodes(cur.sublist(p));
    _shadow = cur;
    final curStr = String.fromCharCodes(cur);
    final reset = lostSentinel > 0 || (!composing && (RegExp(r'\s$').hasMatch(curStr) || cur.length > 40));
    return KbdDelta(bs, text, reset, urgent: lostSentinel > 0);
  }
}

/// One server-sent event.
class SseEvent {
  const SseEvent(this.event, this.data);
  final String event;
  final String data;
}

/// Turns a stream of lines into server-sent events (text/event-stream framing).
Stream<SseEvent> parseSse(Stream<String> lines) async* {
  var event = 'message';
  final data = <String>[];
  await for (final raw in lines) {
    final line = raw.endsWith('\r') ? raw.substring(0, raw.length - 1) : raw;
    if (line.isEmpty) {
      if (data.isNotEmpty) yield SseEvent(event, data.join('\n'));
      event = 'message';
      data.clear();
      continue;
    }
    if (line.startsWith(':')) continue; // comment / keep-alive
    final i = line.indexOf(':');
    final field = i < 0 ? line : line.substring(0, i);
    var value = i < 0 ? '' : line.substring(i + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    if (field == 'event') {
      event = value;
    } else if (field == 'data') {
      data.add(value);
    }
  }
}

/// Pulls the device token out of a pairing response's Set-Cookie header.
String? tokenFromSetCookie(String? header) {
  if (header == null) return null;
  final m = RegExp(r'hyprhole_token=([^;,\s]+)').firstMatch(header);
  return m?.group(1);
}

/// Normalises what the user typed as the desktop address: adds http:// and the
/// default port 7878 when missing.
Uri? parseServer(String input) {
  var s = input.trim();
  if (s.isEmpty) return null;
  if (!s.contains('://')) s = 'http://$s';
  final u = Uri.tryParse(s);
  if (u == null || u.host.isEmpty || !(u.scheme == 'http' || u.scheme == 'https')) return null;
  final port = u.hasPort ? u.port : (u.scheme == 'http' ? 7878 : 443);
  final path = u.path.endsWith('/') ? u.path.substring(0, u.path.length - 1) : u.path;
  return Uri(scheme: u.scheme, host: u.host, port: port, path: path);
}
