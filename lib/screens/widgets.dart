import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../api.dart';
import '../main.dart';
import '../models.dart';
import '../session.dart';
import 'app_view.dart';
import 'home.dart';
import 'settings.dart';

// Design tokens, shared with the PWA (web/style.css).
const kBg = Color(0xFF0B0D10);
const kSurface = Color(0xFF151A21);
const kSurface2 = Color(0xFF1D232C);
const kHairline = Color(0x0FFFFFFF);
const kText = Color(0xFFE8EDF3);
const kMuted = Color(0xFF8B96A5);
const kAccent = Color(0xFF5AA9FF);
const kPositive = Color(0xFF3DDC84);
const kDanger = Color(0xFFFF6B6B);

/// [ms] of motion, or none when the system asks for reduced motion.
Duration motion(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: ms);

/// A card or tile that reacts the moment a finger lands: scales to .97 and brightens.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.onTap,
    required this.child,
    this.color = kSurface,
    this.pressedColor = kSurface2,
    this.radius = 20,
  });
  final VoidCallback onTap;
  final Widget child;
  final Color color;
  final Color pressedColor;
  final double radius;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  Offset _start = Offset.zero;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final d = motion(context, 120);
    // Listener for instant feedback (a tap recogniser waits up to 100 ms); a drag
    // that turns into a scroll un-presses it.
    return Listener(
      onPointerDown: (e) {
        _start = e.position;
        _set(true);
      },
      onPointerMove: (e) {
        if ((e.position - _start).distance > kTouchSlop) _set(false);
      },
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _down ? 0.97 : 1,
            duration: d,
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: d,
              curve: Curves.easeOut,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: _down ? widget.pressedColor : widget.color,
                borderRadius: BorderRadius.circular(widget.radius),
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// An app's icon from the desktop (PNG or SVG), or its initial.
class AppIcon extends StatelessWidget {
  const AppIcon({super.key, required this.session, required this.app, this.size = 52, this.fallback});
  final Session session;
  final DesktopApp? app;
  final double size;
  final String? fallback;

  @override
  Widget build(BuildContext context) {
    final name = app?.name ?? fallback ?? '?';
    final initial = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: kSurface2, borderRadius: BorderRadius.circular(size * 4 / 15)),
      child: Text(name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
          style: TextStyle(fontSize: size * 0.45, fontWeight: FontWeight.w600, color: kText)),
    );
    final a = app;
    if (a == null || !a.hasIcon) return initial;
    return SizedBox(
      width: size,
      height: size,
      child: FutureBuilder<Fetched?>(
        future: session.icon(a),
        builder: (context, snap) {
          final f = snap.data;
          if (f == null) return snap.connectionState == ConnectionState.done ? initial : const SizedBox();
          if (f.isSvg) {
            return SvgPicture.memory(f.bytes, width: size, height: size, placeholderBuilder: (_) => initial);
          }
          return Image.memory(f.bytes, width: size, height: size, errorBuilder: (_, _, _) => initial);
        },
      ),
    );
  }
}

/// Green/red/grey connection dot.
class ConnDot extends StatelessWidget {
  const ConnDot({super.key, required this.conn});
  final Conn conn;

  @override
  Widget build(BuildContext context) {
    final color = switch (conn) {
      Conn.connected => kPositive,
      Conn.disconnected => kDanger,
      Conn.connecting => kMuted,
    };
    return Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
  }
}

Route<void> _route(Widget page) => PageRouteBuilder(
      pageBuilder: (_, _, _) => page,
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      transitionsBuilder: (context, anim, _, child) => MediaQuery.disableAnimationsOf(context)
          ? child
          : FadeTransition(opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut), child: child),
    );

void pushHome(BuildContext context, Session s) => Navigator.of(context).push(_route(HomeScreen(session: s)));

void pushSettings(BuildContext context, AppState state, Session s) {
  s.loadSettings(); // another phone may have changed them (the PWA re-reads them here too)
  Navigator.of(context).push(_route(SettingsScreen(state: state, session: s)));
}

/// [addr] and [thumb]: the window being opened from its card, so the view grows out
/// of the card and shows the thumbnail until the stream catches up.
void pushAppView(BuildContext context, Session s, {bool replace = false, String? addr, Uint8List? thumb}) {
  final r = _route(AppViewScreen(session: s, addr: addr, thumb: thumb));
  replace ? Navigator.of(context).pushReplacement(r) : Navigator.of(context).push(r);
}
