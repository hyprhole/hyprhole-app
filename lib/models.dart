import 'package:flutter/services.dart';

// Data shapes returned by hyprholed (see hyprhole/src/apps.rs and windows.rs).

class DesktopApp {
  DesktopApp({required this.id, required this.name, this.generic, required this.hasIcon});

  factory DesktopApp.fromJson(Map<String, dynamic> j) => DesktopApp(
        id: j['id'] as String,
        name: (j['name'] as String?) ?? '',
        generic: j['generic'] as String?,
        hasIcon: j['has_icon'] == true,
      );

  final String id;
  final String name;
  final String? generic;
  final bool hasIcon;

  bool matches(String q) =>
      q.isEmpty || name.toLowerCase().contains(q) || (generic ?? '').toLowerCase().contains(q);
}

class WindowInfo {
  WindowInfo({
    required this.addr,
    required this.title,
    required this.cls,
    required this.workspace,
    required this.onPhone,
    this.app,
  });

  factory WindowInfo.fromJson(Map<String, dynamic> j) => WindowInfo(
        addr: j['addr'] as String,
        title: (j['title'] as String?) ?? '',
        cls: (j['class'] as String?) ?? '',
        workspace: '${j['workspace'] ?? ''}',
        onPhone: j['on_phone'] == true,
        app: j['app'] as String?,
      );

  final String addr;
  final String title;
  final String cls;
  final String workspace;
  final bool onPhone;
  final String? app;
}

/// Size of the area the stream is shown in, in logical pixels (CSS pixels on the web client).
class StreamViewport {
  const StreamViewport(this.w, this.h, this.dpr);
  final double w;
  final double h;
  final double dpr;

  Map<String, dynamic> toJson() => {'w': w, 'h': h, 'dpr': dpr};

  String get key => '${w.round()}x${h.round()}@$dpr';
}

/// How phones show windows (`/api/settings`). Stored on the desktop, so the PWA and
/// the Android and iOS apps all show the same thing.
class PhoneSettings {
  PhoneSettings({
    required this.borders,
    required this.fitKeyboard,
    required this.touch,
    required this.gap,
    required this.border,
    required this.color,
  });

  factory PhoneSettings.fromJson(Map<String, dynamic> j) {
    final f = (j['frame'] as Map?) ?? const {};
    return PhoneSettings(
      borders: j['borders'] == true,
      fitKeyboard: j['fit_keyboard'] == true,
      touch: j['touch'] != false,
      gap: (f['gap'] as num?)?.toDouble() ?? 0,
      border: (f['border'] as num?)?.toDouble() ?? 0,
      color: cssColor(f['color'] as String?) ?? 0xffffffff,
    );
  }

  /// Draw the desktop's gap and border around the window.
  final bool borders;

  /// Shrink the window to the part of the screen the on-screen keyboard leaves free.
  final bool fitKeyboard;

  /// Send real touches, so apps scroll, zoom and select by themselves. Off: tap
  /// clicks, long-press right-clicks, drag scrolls.
  final bool touch;

  /// The desktop's outer gap, border width and active border colour (ARGB).
  final double gap;
  final double border;
  final int color;

  /// Space the frame takes on each side of the window.
  double get inset => borders ? gap + border : 0;
}

/// Dominant colours (ARGB) of the streamed window's top and bottom rows (`chrome`).
class WindowChrome {
  const WindowChrome(this.top, this.bottom);
  final int top;
  final int bottom;

  static WindowChrome? fromJson(Map<String, dynamic> j) {
    final top = cssColor(j['top'] as String?), bottom = cssColor(j['bottom'] as String?);
    return top == null || bottom == null ? null : WindowChrome(top, bottom);
  }
}

/// A text field gained or lost focus in the window on the phone (`ime`).
class ImeRequest {
  const ImeRequest({required this.show, this.purpose = 'text', this.autocorrect = false, this.capitalize = false, this.multiline = false});

  factory ImeRequest.fromJson(Map<String, dynamic> j) => ImeRequest(
        show: j['show'] == true,
        purpose: (j['purpose'] as String?) ?? 'text',
        autocorrect: j['autocorrect'] == true,
        capitalize: j['capitalize'] == true,
        multiline: j['multiline'] == true,
      );

  final bool show;
  final String purpose;
  final bool autocorrect;
  final bool capitalize;
  final bool multiline;

  /// Phone keyboard for the field's purpose (terminals and passwords: plain, no suggestions).
  TextInputType get keyboardType => switch (purpose) {
        'email' => TextInputType.emailAddress,
        'url' => TextInputType.url,
        'number' => TextInputType.number,
        'phone' => TextInputType.phone,
        _ => TextInputType.multiline,
      };
  bool get suggestions => purpose != 'password' && purpose != 'terminal';
}

/// A desktop notification (`notify`); [addr] is its window, if any.
class DesktopNotification {
  DesktopNotification({required this.id, required this.app, required this.title, required this.body, this.addr});

  factory DesktopNotification.fromJson(Map<String, dynamic> j) => DesktopNotification(
        id: (j['id'] as num?)?.toInt() ?? 0,
        app: (j['app'] as String?) ?? '',
        title: (j['title'] as String?) ?? '',
        body: (j['body'] as String?) ?? '',
        addr: j['addr'] as String?,
      );

  final int id;
  final String app;
  final String title;
  final String body;
  final String? addr;
}

/// CSS `#rrggbbaa` / `#rrggbb` → ARGB.
int? cssColor(String? css) {
  if (css == null || !css.startsWith('#')) return null;
  final h = css.substring(1);
  if (h.length == 6) return int.tryParse('ff$h', radix: 16);
  if (h.length == 8) return int.tryParse(h.substring(6) + h.substring(0, 6), radix: 16);
  return null;
}
