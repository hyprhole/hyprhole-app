import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../models.dart';
import '../session.dart';
import 'widgets.dart';

/// Windows, the main screen: every desktop window with a live thumbnail (windows on
/// the phone first), plus the button that opens the app drawer.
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
    return Scaffold(
      appBar: AppBar(
        title: ListenableBuilder(
          listenable: s,
          builder: (context, _) => Row(children: [
            ConnDot(conn: s.conn),
            const SizedBox(width: 10),
            Expanded(child: Text(widget.state.host, overflow: TextOverflow.ellipsis)),
          ]),
        ),
        actions: [
          IconButton(tooltip: 'Start an app', icon: const Icon(Icons.apps), onPressed: () => pushHome(context, s)),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings),
            onPressed: () => pushSettings(context, widget.state, s),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: s,
        builder: (context, _) {
          final wins = [...s.windows]..sort((a, b) => (b.onPhone ? 1 : 0) - (a.onPhone ? 1 : 0));
          if (wins.isEmpty) return const Center(child: Text('No windows open on the desktop'));
          return GridView.builder(
            padding: const EdgeInsets.all(12),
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
              onTap: () {
                if (s.openWindow(wins[i].addr)) pushAppView(context, s);
              },
            ),
          );
        },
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
  final VoidCallback onTap;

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
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Container(
                    color: Colors.black,
                    child: _img == null
                        ? null
                        : Image.memory(_img!, fit: BoxFit.contain, gaplessPlayback: true),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: [
                      AppIcon(session: s, app: app, size: 24, fallback: w.cls),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(w.title.isEmpty ? w.cls : w.title,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                            Text('${app?.name ?? w.cls} · ${w.onPhone ? 'on phone' : 'workspace ${w.workspace}'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (w.onPhone)
              Positioned(
                left: 8,
                top: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(10)),
                  child: Text('On phone', style: TextStyle(fontSize: 11, color: scheme.onPrimary)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
