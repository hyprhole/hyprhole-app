import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models.dart';
import '../session.dart';
import 'widgets.dart';

/// Windows, the main screen: every desktop window with a live thumbnail (windows on
/// the phone first), plus the Apps dock that opens the app drawer.
class RecentsScreen extends StatefulWidget {
  const RecentsScreen({super.key, required this.state, required this.session});
  final AppState state;
  final Session session;

  @override
  State<RecentsScreen> createState() => _RecentsScreenState();
}

class _RecentsScreenState extends State<RecentsScreen> with WidgetsBindingObserver {
  final _tick = ValueNotifier<int>(0);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(milliseconds: 1500), (_) => _tick.value++);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _tick.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.session.resumed();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final mq = MediaQuery.of(context);
    // Until the app view reports its exact area, estimate it: the whole screen.
    s.reportViewport(StreamViewport(mq.size.width, mq.size.height, mq.devicePixelRatio), initial: true);
    final thumbW = math.min(720, (mq.size.width / 2 * mq.devicePixelRatio).round());
    final bottom = mq.padding.bottom;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 84,
        titleSpacing: 16,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.state.host,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: kText)),
            ListenableBuilder(
              listenable: s,
              builder: (context, _) => _Status(conn: s.conn, onRetry: s.resumed),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => pushSettings(context, widget.state, s),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: ListenableBuilder(
              listenable: s,
              builder: (context, _) {
                final wins = [...s.windows]..sort((a, b) => (b.onPhone ? 1 : 0) - (a.onPhone ? 1 : 0));
                if (wins.isEmpty) {
                  return Padding(
                    padding: EdgeInsets.only(bottom: _dockSpace + bottom),
                    child: EmptyWindows(onOpen: () => pushHome(context, s)),
                  );
                }
                return GridView.builder(
                  // Room at the bottom so the last cards clear the Apps dock.
                  padding: EdgeInsets.fromLTRB(16, 8, 16, _dockSpace + bottom),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 0.62,
                  ),
                  itemCount: wins.length,
                  itemBuilder: (context, i) => _Card(
                    key: ValueKey(wins[i].addr),
                    session: s,
                    win: wins[i],
                    tick: _tick,
                    thumbW: thumbW,
                    onTap: (thumb) {
                      HapticFeedback.lightImpact();
                      final addr = wins[i].addr;
                      if (s.openWindow(addr)) pushAppView(context, s, addr: addr, thumb: thumb);
                    },
                  ),
                );
              },
            ),
          ),
          // Start an app: in the thumb zone, above the gesture bar.
          Positioned(
            left: 0,
            right: 0,
            bottom: bottom + 16,
            child: Center(child: _AppsDock(onTap: () => pushHome(context, s))),
          ),
        ],
      ),
    );
  }
}

/// Dock height plus the space around it.
const _dockSpace = 16 + 56 + 16.0;

/// The chip on a card's thumbnail: where the window lives.
String workspaceLabel(WindowInfo w) {
  if (w.onPhone) return 'On phone';
  if (w.workspace.startsWith('special')) return 'Hidden';
  return w.workspace.isEmpty ? '' : 'WS ${w.workspace}';
}

class _Status extends StatelessWidget {
  const _Status({required this.conn, required this.onRetry});
  final Conn conn;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final label = switch (conn) {
      Conn.connected => 'Connected',
      Conn.connecting => 'Connecting…',
      Conn.disconnected => 'Offline',
    };
    return Row(children: [
      ConnDot(conn: conn),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(fontSize: 13, color: kMuted)),
      if (conn == Conn.disconnected)
        TextButton(
          onPressed: onRetry,
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          child: const Text('Retry'),
        ),
    ]);
  }
}

class _AppsDock extends StatelessWidget {
  const _AppsDock({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(999)),
        boxShadow: [BoxShadow(color: Color(0x73000000), blurRadius: 24, offset: Offset(0, 8))],
      ),
      child: Pressable(
        radius: 999,
        color: kSurface2,
        pressedColor: const Color(0xFF262D38),
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        child: const SizedBox(
          height: 56,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.apps, color: kText),
                SizedBox(width: 10),
                Text('Apps', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kText)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// No windows on the desktop: say so and offer the app drawer.
class EmptyWindows extends StatelessWidget {
  const EmptyWindows({super.key, required this.onOpen});
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.desktop_windows_outlined, size: 48, color: kMuted),
            const SizedBox(height: 16),
            const Text('No open windows', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: kText)),
            const SizedBox(height: 6),
            const Text('Start an app to use it here', style: TextStyle(fontSize: 13, color: kMuted)),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: onOpen,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              child: const Text('Open an app'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Card extends StatefulWidget {
  const _Card({
    super.key,
    required this.session,
    required this.win,
    required this.tick,
    required this.thumbW,
    required this.onTap,
  });
  final Session session;
  final WindowInfo win;
  final ValueNotifier<int> tick;
  final int thumbW;
  final void Function(Uint8List? thumb) onTap;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  Uint8List? _img;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    widget.tick.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    widget.tick.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    _loading = true;
    try {
      final f = await widget.session.thumbnail(widget.win.addr, widget.thumbW);
      if (mounted) setState(() => _img = f.bytes); // keep the old frame until the new one is in
    } catch (_) {
      // Window gone or not capturable yet; keep whatever we had.
    } finally {
      _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.win;
    final s = widget.session;
    final app = s.appById(w.app);
    final chip = workspaceLabel(w);
    return Pressable(
      onTap: () => widget.onTap(_img),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Hero(
                  tag: 'win-${w.addr}', // grows into the app view
                  child: Container(
                    color: Colors.black,
                    child: _img == null
                        ? null
                        : Image.memory(_img!, fit: BoxFit.cover, alignment: Alignment.topCenter, gaplessPlayback: true),
                  ),
                ),
                if (chip.isNotEmpty)
                  Positioned(
                    left: 8,
                    top: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: w.onPhone ? kAccent : const Color(0xB30B0D10),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(chip,
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: w.onPhone ? kBg : kText)),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
            child: Row(
              children: [
                AppIcon(session: s, app: app, size: 24, fallback: w.cls),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(w.title.isEmpty ? w.cls : w.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: kText)),
                      Text(app?.name ?? w.cls,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, color: kMuted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
