import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../api.dart';
import '../main.dart';
import '../models.dart';
import '../session.dart';
import 'app_view.dart';
import 'home.dart';
import 'settings.dart';

/// An app's icon from the desktop (PNG or SVG), or its initial.
class AppIcon extends StatelessWidget {
  const AppIcon({super.key, required this.session, required this.app, this.size = 52, this.fallback});
  final Session session;
  final DesktopApp? app;
  final double size;
  final String? fallback;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = app?.name ?? fallback ?? '?';
    final initial = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(size * 0.28)),
      child: Text(name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase(),
          style: TextStyle(fontSize: size * 0.45, color: scheme.onSecondaryContainer)),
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
      Conn.connected => const Color(0xFF9ECE6A),
      Conn.disconnected => const Color(0xFFF7768E),
      Conn.connecting => Colors.grey,
    };
    return Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
  }
}

Route<void> _route(Widget page) => PageRouteBuilder(
      pageBuilder: (_, _, _) => page,
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
    );

void pushHome(BuildContext context, Session s) => Navigator.of(context).push(_route(HomeScreen(session: s)));

void pushSettings(BuildContext context, AppState state, Session s) {
  s.loadSettings(); // another phone may have changed them (the PWA re-reads them here too)
  Navigator.of(context).push(_route(SettingsScreen(state: state, session: s)));
}

void pushAppView(BuildContext context, Session s, {bool replace = false}) {
  final r = _route(AppViewScreen(session: s));
  replace ? Navigator.of(context).pushReplacement(r) : Navigator.of(context).push(r);
}
