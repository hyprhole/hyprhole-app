import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'screens/connect.dart';
import 'screens/recents.dart';
import 'screens/pair.dart';
import 'screens/widgets.dart';
import 'session.dart';
import 'system.dart';

final messenger = GlobalKey<ScaffoldMessengerState>();
final navigator = GlobalKey<NavigatorState>();

void toast(String msg) {
  messenger.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(milliseconds: 2600)));
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final state = AppState()..load();
  initQuickActions((addr) {
    HapticFeedback.lightImpact();
    state.openFromSystem(addr);
  });
  unawaited(initNotifications(state.openFromSystem));
  initShare(state.shared);
  runApp(HyprholeApp(state: state));
}

enum Phase { loading, connect, pair, ready }

/// Which desktop we talk to, whether we're paired, and the live session.
class AppState extends ChangeNotifier {
  static const _serverKey = 'server';
  static const _tokenKey = 'token';
  final _secure = const FlutterSecureStorage();

  Phase phase = Phase.loading;
  Api? api;
  String host = 'Desktop';
  Session? session;
  String? error;

  /// Window to open once connected ('' = just Windows), from a quick action or notification.
  String? _wantOpen;
  final List<SharedMediaFile> _shared = [];

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final server = prefs.getString(_serverKey);
    if (server == null) return _go(Phase.connect);
    final token = await _secure.read(key: _tokenKey);
    api = Api(Uri.parse(server), token: token);
    await _check();
  }

  /// Ask the desktop whether our token is still paired.
  Future<void> _check() async {
    try {
      final st = await api!.status();
      host = (st['host'] as String?)?.isNotEmpty == true ? st['host'] as String : 'Desktop';
      error = null;
      if (st['paired'] == true) {
        _startSession();
      } else {
        await _secure.delete(key: _tokenKey);
        api!.token = null;
        _go(Phase.pair);
      }
    } catch (e) {
      error = 'Cannot reach ${api!.base.host}: $e';
      _go(Phase.connect);
    }
  }

  Future<void> retry() async {
    if (api == null) return _go(Phase.connect);
    _go(Phase.loading);
    await _check();
  }

  Future<void> connect(Uri server) async {
    final prefs = await SharedPreferences.getInstance();
    final token = await _secure.read(key: _tokenKey);
    final same = prefs.getString(_serverKey) == server.toString();
    api = Api(server, token: same ? token : null);
    await prefs.setString(_serverKey, server.toString());
    if (!same) await _secure.delete(key: _tokenKey);
    _go(Phase.loading);
    await _check();
  }

  Future<void> paired(String token) async {
    await _secure.write(key: _tokenKey, value: token);
    api!.token = token;
    _startSession();
  }

  /// Ends the session: closes any app/recents screen still showing it, stops its
  /// network activity now, and frees it once those screens are gone.
  void _endSession() {
    final old = session;
    session = null;
    navigator.currentState?.popUntil((r) => r.isFirst);
    updateQuickActions(const []);
    if (old != null) {
      old.removeListener(_openWanted);
      old.close();
      Future<void>.delayed(const Duration(seconds: 1), old.dispose);
    }
  }

  void _startSession() {
    _endSession();
    session = Session(api: api!, onToast: toast, onUnpaired: unpaired, onNotify: showNotification)
      ..addListener(_openWanted);
    _go(Phase.ready);
    unawaited(_sendShared());
  }

  /// A quick action or notification was tapped: open [addr] (null = Windows).
  void openFromSystem(String? addr) {
    _wantOpen = addr ?? '';
    _openWanted();
  }

  void _openWanted() {
    final s = session, want = _wantOpen;
    if (s == null || want == null || !s.connected) return;
    _wantOpen = null;
    navigator.currentState?.popUntil((r) => r.isFirst);
    if (want.isNotEmpty && s.openWindow(want)) pushAppView(navigator.currentContext!, s, addr: want);
  }

  /// Text and files shared from other apps (Android).
  void shared(List<SharedMediaFile> files) {
    if (files.isEmpty) return;
    _shared.addAll(files);
    sharesHandled();
    unawaited(_sendShared());
  }

  Future<void> _sendShared() async {
    final s = session;
    if (s == null) return; // sent once paired
    final files = [..._shared];
    _shared.clear();
    for (final f in files) {
      if (isSharedText(f)) {
        s.shareText(f.path);
        continue;
      }
      final name = f.path.split('/').last;
      try {
        toast('Saved to ${await api!.upload(name, await File(f.path).readAsBytes())}');
      } catch (e) {
        toast('Could not send $name: $e');
      }
    }
  }

  /// The desktop no longer knows our token (revoked).
  void unpaired() {
    if (phase != Phase.ready) return;
    _endSession();
    unawaited(_secure.delete(key: _tokenKey));
    api?.token = null;
    toast('This phone was unpaired');
    _go(Phase.pair);
  }

  /// Forget the desktop entirely.
  Future<void> forget() async {
    _endSession();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_serverKey);
    await _secure.delete(key: _tokenKey);
    api = null;
    error = null;
    _go(Phase.connect);
  }

  void _go(Phase p) {
    phase = p;
    notifyListeners();
  }
}

class HyprholeApp extends StatelessWidget {
  const HyprholeApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: kAccent, brightness: Brightness.dark).copyWith(
      primary: kAccent,
      onPrimary: kBg,
      surface: kBg,
      onSurface: kText,
      onSurfaceVariant: kMuted,
      surfaceContainer: kSurface,
      surfaceContainerHigh: kSurface,
      surfaceContainerHighest: kSurface2,
      outlineVariant: kHairline,
      error: kDanger,
    );
    return MaterialApp(
      title: 'Hyprhole',
      scaffoldMessengerKey: messenger,
      navigatorKey: navigator,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
        scaffoldBackgroundColor: kBg,
        appBarTheme: const AppBarTheme(backgroundColor: kBg, surfaceTintColor: Colors.transparent),
      ),
      home: ListenableBuilder(
        listenable: state,
        builder: (context, _) => switch (state.phase) {
          Phase.loading => const Scaffold(body: Center(child: CircularProgressIndicator())),
          Phase.connect => ConnectScreen(state: state),
          Phase.pair => PairScreen(state: state),
          Phase.ready => RecentsScreen(state: state, session: state.session!),
        },
      ),
    );
  }
}
