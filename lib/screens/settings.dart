import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../session.dart';
import 'widgets.dart';

/// Settings, opened from Windows. The switches are stored on the desktop, so they
/// are the same in the PWA and the Android and iOS apps.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.state, required this.session});
  final AppState state;
  final Session session;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final st = session.settings;
          if (st == null) return const Center(child: CircularProgressIndicator());
          return ListView(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
            children: [
              _Section('Display', [
                _Row(
                  icon: Icons.crop_square,
                  title: 'Window borders',
                  subtitle: 'Gaps and borders around apps, like on the desktop',
                  value: st.borders,
                  onChanged: (v) => session.updateSettings({'borders': v}),
                ),
                _Row(
                  icon: Icons.keyboard_outlined,
                  title: 'Fit above keyboard',
                  subtitle: 'Shrink the app while typing so the keyboard never covers it',
                  value: st.fitKeyboard,
                  onChanged: (v) => session.updateSettings({'fit_keyboard': v}),
                ),
              ]),
              _Section('Input', [
                _Row(
                  icon: Icons.touch_app_outlined,
                  title: 'Real touch',
                  subtitle: 'Apps scroll, zoom and select by touch themselves. '
                      'Off: tap clicks, long-press right-clicks, drag scrolls',
                  value: st.touch,
                  onChanged: (v) => session.updateSettings({'touch': v}),
                ),
              ]),
              // Only the native app keeps a pairing to forget; the PWA uses the browser's cookie.
              _Section('This phone', [
                _Row(
                  icon: Icons.link_off,
                  title: 'Forget this desktop',
                  color: kDanger,
                  onTap: () {
                    Navigator.of(context).popUntil((r) => r.isFirst);
                    state.forget();
                  },
                ),
              ]),
            ],
          );
        },
      ),
    );
  }
}

/// A header and its rows on one rounded surface.
class _Section extends StatelessWidget {
  const _Section(this.title, this.rows);
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
          child: Text(title.toUpperCase(),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 0.52, color: kMuted)),
        ),
        Material(
          color: kSurface,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) const Divider(height: 1, thickness: 1, indent: 62, color: kHairline),
                rows[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A setting: the whole row is the touch target and flips its switch ([value]),
/// or runs [onTap] when it has no switch.
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.onChanged,
    this.onTap,
    this.color = kAccent,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final bool? value;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onTap;
  final Color color;

  void _toggle(bool v) {
    HapticFeedback.selectionClick();
    onChanged!(v);
  }

  @override
  Widget build(BuildContext context) {
    final v = value;
    return MergeSemantics(
      child: InkWell(
        onTap: v == null ? onTap : () => _toggle(!v),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(8)),
                  child: Icon(icon, size: 18, color: color),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: TextStyle(fontSize: 15, color: color == kDanger ? kDanger : kText)),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(subtitle!, style: const TextStyle(fontSize: 13, color: kMuted)),
                      ],
                    ],
                  ),
                ),
                if (v != null) ...[
                  const SizedBox(width: 12),
                  Switch(value: v, onChanged: _toggle),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
