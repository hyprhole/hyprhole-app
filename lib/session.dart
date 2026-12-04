// A paired connection to one desktop: the live window list (SSE), the app list,
// and the WebRTC session (H.264 video + "ctl" data channel for control and input).
// Mirrors the logic of hyprhole/web/app.js.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;

import 'api.dart';
import 'input.dart';
import 'models.dart';
import 'system.dart';

enum Conn { connecting, connected, disconnected }

class Session extends ChangeNotifier {
  Session({required this.api, required this.onToast, required this.onUnpaired, required this.onNotify}) {
    _init();
  }

  final Api api;
  final void Function(String) onToast;
  final VoidCallback onUnpaired;
  final void Function(DesktopNotification) onNotify;

  final RTCVideoRenderer renderer = RTCVideoRenderer();
  List<DesktopApp> apps = [];
  PhoneSettings? settings;
  List<WindowInfo> windows = [];
  Conn conn = Conn.connecting;
  /// Address of the window shown on the phone, or null.
  String? activeAddr;

  /// Window address being opened, or 'launch'.
  String? pendingOpen;

  /// Overlay text in the app view ("Opening…"), or null.
  String? status;

  /// Whether the app view should close (window closed or open failed). A flag
  /// rather than an event, so an app view that opens after it was set still sees it.
  bool closeRequested = false;

  /// Colours of the streamed window's top and bottom rows, once the daemon sent them.
  WindowChrome? chrome;
  ImeRequest? ime;

  bool get connected => conn == Conn.connected;

  RTCPeerConnection? _pc;
  RTCDataChannel? _dc;
  int _rtcGen = 0;
  int _retry = 0;
  Timer? _reconnectTimer;
  Timer? _launchTimer;
  Timer? _vpTimer;
  StreamViewport? _viewport;
  String _sentViewport = '';
  int _appViewToken = 0;
  bool _appViewVisible = false;
  http.Client? _sse;
  bool _disposed = false;
  bool _cursor = false;
  String? _pendingShare;
  final Map<String, Future<Fetched?>> _icons = {};

  Future<void> _init() async {
    await renderer.initialize();
    renderer.onResize = () => _notify();
    unawaited(loadApps());
    unawaited(loadSettings());
    unawaited(_runEvents());
    // Give the first layout a moment to report the real viewport.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!_disposed) unawaited(connectRtc());
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _handleError(Object e, String what) {
    if (e is ApiException && e.unauthorized) {
      onUnpaired();
    } else {
      onToast('$what: $e');
    }
  }

  // ---------------------------------------------------------------- apps & icons

  Future<void> loadApps() async {
    try {
      final list = await api.json('GET', '/api/apps') as List;
      apps = list.map((j) => DesktopApp.fromJson(j as Map<String, dynamic>)).toList();
      _notify();
    } catch (e) {
      _handleError(e, 'Could not load apps');
    }
  }

  // ---------------------------------------------------------------- settings

  Future<void> loadSettings() async {
    try {
      settings = PhoneSettings.fromJson(await api.json('GET', '/api/settings') as Map<String, dynamic>);
      _notify();
    } catch (e) {
      _handleError(e, 'Could not load settings');
    }
  }

  /// Change some settings (`borders`, `fit_keyboard`, `touch`) for every phone.
  Future<void> updateSettings(Map<String, dynamic> patch) async {
    try {
      settings = PhoneSettings.fromJson(await api.json('PUT', '/api/settings', body: patch) as Map<String, dynamic>);
    } catch (e) {
      _handleError(e, 'Could not save');
    }
    _notify();
  }

  Future<void> reloadApps() async {
    try {
      await api.json('POST', '/api/apps/reload');
      _icons.clear();
      await loadApps();
    } catch (e) {
      _handleError(e, 'Could not reload apps');
    }
  }

  DesktopApp? appById(String? id) {
    if (id == null) return null;
    for (final a in apps) {
      if (a.id == id) return a;
    }
    return null;
  }

  Future<Fetched?> icon(DesktopApp app) => _icons.putIfAbsent(app.id, () async {
        try {
          return await api.bytes('/api/apps/${Uri.encodeComponent(app.id)}/icon');
        } catch (_) {
          return null;
        }
      });

  Future<Fetched> thumbnail(String addr, int width) =>
      api.bytes('/api/windows/$addr/thumb', {'w': '$width', 't': '${DateTime.now().millisecondsSinceEpoch}'});

  // ---------------------------------------------------------------- window list (SSE)

  Future<void> _runEvents() async {
    var backoff = 0;
    while (!_disposed) {
      final client = http.Client();
      _sse = client;
      try {
        final req = http.Request('GET', api.url('/api/events'))
          ..headers.addAll(api.authHeaders)
          ..headers['Accept'] = 'text/event-stream';
        final resp = await client.send(req).timeout(Api.timeout);
        if (resp.statusCode == 401) {
          client.close();
          onUnpaired();
          return;
        }
        if (resp.statusCode != 200) throw ApiException(resp.statusCode, 'events: HTTP ${resp.statusCode}');
        backoff = 0;
        // The daemon sends a keep-alive comment every 15 s; silence means a dead link.
        final lines = resp.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .timeout(const Duration(seconds: 40));
        await for (final ev in parseSse(lines)) {
          if (ev.event == 'windows') {
            final list = jsonDecode(ev.data) as List;
            windows = list.map((j) => WindowInfo.fromJson(j as Map<String, dynamic>)).toList();
            updateQuickActions(windows);
            _notify();
          }
        }
      } catch (_) {
        // Fall through to reconnect.
      } finally {
        client.close();
      }
      if (_disposed) return;
      await Future<void>.delayed(Duration(milliseconds: math.min(10000, 500 * (1 << backoff))));
      backoff = math.min(backoff + 1, 5);
    }
  }

  // ---------------------------------------------------------------- WebRTC

  Future<void> connectRtc() async {
    final gen = ++_rtcGen;
    _reconnectTimer?.cancel();
    await _closePc();
    conn = Conn.connecting;
    _notify();
    try {
      final pc = await createPeerConnection({
        'sdpSemantics': 'unified-plan',
        'bundlePolicy': 'max-bundle',
        'iceServers': <Map<String, dynamic>>[],
      });
      if (gen != _rtcGen || _disposed) {
        await pc.close();
        return;
      }
      _pc = pc;
      await pc.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
      );
      final dc = await pc.createDataChannel('ctl', RTCDataChannelInit()..ordered = true);
      _dc = dc;
      dc.onDataChannelState = (s) {
        if (gen != _rtcGen) return;
        if (s == RTCDataChannelState.RTCDataChannelOpen) {
          conn = Conn.connected;
          _retry = 0;
          if (_appViewVisible && activeAddr != null) send({'t': 'open', 'addr': activeAddr});
          _flushViewport();
          send({'t': 'cursor', 'show': _cursor});
          final text = _pendingShare;
          _pendingShare = null;
          if (text != null) shareText(text);
        } else if (s == RTCDataChannelState.RTCDataChannelClosed) {
          conn = Conn.disconnected;
        }
        _notify();
      };
      dc.onMessage = (m) {
        if (gen == _rtcGen && !m.isBinary) _onCtl(m.text);
      };
      pc.onTrack = (e) async {
        if (gen != _rtcGen || e.track.kind != 'video') return;
        if (e.streams.isNotEmpty) {
          renderer.srcObject = e.streams.first;
        } else {
          final s = await createLocalMediaStream('hyprhole');
          await s.addTrack(e.track);
          renderer.srcObject = s;
        }
        _notify();
      };
      pc.onConnectionState = (s) {
        if (gen != _rtcGen) return;
        switch (s) {
          case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
            _scheduleReconnect();
          case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
            conn = Conn.disconnected;
            _notify();
          default:
        }
      };
      final gathered = Completer<void>();
      pc.onIceGatheringState = (s) {
        if (s == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) gathered.complete();
      };
      final offer = await pc.createOffer({});
      await pc.setLocalDescription(offer);
      await gathered.future.timeout(const Duration(milliseconds: 1500), onTimeout: () {});
      final local = await pc.getLocalDescription();
      final vp = _viewport ?? const StreamViewport(390, 780, 3);
      _sentViewport = vp.key;
      final hz = PlatformDispatcher.instance.views.first.display.refreshRate.round();
      final answer = await api.json('POST', '/api/session', body: {
        'offer': {'type': local!.type, 'sdp': local.sdp},
        'viewport': {...vp.toJson(), if (hz > 0) 'hz': hz},
      }) as Map<String, dynamic>;
      if (gen != _rtcGen) return;
      await pc.setRemoteDescription(RTCSessionDescription(answer['sdp'] as String, answer['type'] as String));
    } catch (e) {
      if (gen != _rtcGen || _disposed) return;
      if (e is ApiException && e.unauthorized) {
        onUnpaired();
        return;
      }
      onToast('Connection failed: $e');
      _scheduleReconnect();
    }
  }

  Future<void> _closePc() async {
    final pc = _pc, dc = _dc;
    _pc = null;
    _dc = null;
    try {
      await dc?.close();
    } catch (_) {}
    try {
      await pc?.close();
    } catch (_) {}
  }

  void _scheduleReconnect() {
    conn = Conn.disconnected;
    _notify();
    _reconnectTimer?.cancel();
    final delay = math.min(10000, 500 * (1 << math.min(_retry++, 5)));
    _reconnectTimer = Timer(Duration(milliseconds: delay), connectRtc);
  }

  /// Called when the app comes back to the foreground.
  void resumed() {
    final s = _pc?.connectionState;
    if (_pc == null ||
        s == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
        s == RTCPeerConnectionState.RTCPeerConnectionStateClosed ||
        s == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
      _retry = 0;
      connectRtc();
    }
  }

  bool send(Map<String, dynamic> msg) {
    final dc = _dc;
    if (dc == null || dc.state != RTCDataChannelState.RTCDataChannelOpen) return false;
    dc.send(RTCDataChannelMessage(jsonEncode(msg)));
    return true;
  }

  void _onCtl(String text) {
    Map<String, dynamic> m;
    try {
      m = jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (m['t']) {
      case 'active':
        activeAddr = m['addr'] as String?;
        if (activeAddr != null) {
          if (pendingOpen != null) {
            pendingOpen = null;
            status = null;
          }
        } else if (_appViewVisible && pendingOpen == null) {
          closeRequested = true; // closed, or sent back to the desktop
        }
        _notify();
      case 'chrome':
        chrome = WindowChrome.fromJson(m) ?? chrome;
        _notify();
      case 'ime':
        ime = ImeRequest.fromJson(m);
        _notify();
      case 'clipboard':
        final text = m['text'];
        if (text is String) unawaited(Clipboard.setData(ClipboardData(text: text)).catchError((_) {}));
      case 'notify':
        final n = DesktopNotification.fromJson(m);
        // Not for the window already in front of the user.
        if (!(_appViewVisible && n.addr != null && n.addr == activeAddr)) onNotify(n);
      case 'error':
        onToast('${m['message']}');
        if (pendingOpen != null) {
          pendingOpen = null;
          status = null;
          closeRequested = true;
          _notify();
        }
    }
  }

  // ---------------------------------------------------------------- open / launch / app view

  bool openWindow(String addr) {
    if (!connected) {
      onToast('Not connected yet');
      return false;
    }
    pendingOpen = addr;
    closeRequested = false;
    status = activeAddr == addr ? null : 'Opening…';
    send({'t': 'open', 'addr': addr});
    _notify();
    return true;
  }

  bool launch(DesktopApp app) {
    if (!connected) {
      onToast('Not connected yet');
      return false;
    }
    pendingOpen = 'launch';
    closeRequested = false;
    status = 'Starting ${app.name}…';
    send({'t': 'launch', 'id': app.id});
    _launchTimer?.cancel();
    _launchTimer = Timer(const Duration(seconds: 12), () {
      if (pendingOpen == 'launch') {
        status = '${app.name} is taking a while… (it may have opened on the desktop)';
        _notify();
      }
    });
    _notify();
    return true;
  }

  /// Whether the daemon paints the mouse pointer into the video: only while a
  /// hardware mouse is in use.
  void setCursor(bool show) {
    if (show == _cursor) return;
    _cursor = show;
    send({'t': 'cursor', 'show': show});
  }

  /// Paste [text] into the window on the phone (via the desktop clipboard).
  void paste(String text) => send({'t': 'paste', 'text': text});

  /// Text shared from another app: pasted into the open window, else put on the
  /// desktop clipboard.
  void shareText(String text) {
    final open = _appViewVisible && activeAddr != null;
    if (!send({'t': open ? 'paste' : 'clipboard', 'text': text})) {
      _pendingShare = text; // sent once connected
    } else if (!open) {
      onToast('Copied to the desktop clipboard');
    }
  }

  /// Send the window on the phone back to the desktop now.
  void release() => send({'t': 'close'});

  int enterAppView() {
    _appViewVisible = true;
    return ++_appViewToken;
  }

  void leaveAppView(int token) {
    if (token != _appViewToken) return; // a newer app view has taken over
    _appViewVisible = false;
    send({'t': 'home'});
  }

  /// The app view's video area changed size (rotation, keyboard). The phone
  /// monitor is resized to match so apps reflow like native ones.
  void reportViewport(StreamViewport vp, {bool initial = false}) {
    if (initial && _viewport != null) return;
    _viewport = vp;
    _vpTimer?.cancel();
    _vpTimer = Timer(const Duration(milliseconds: 250), _flushViewport);
  }

  void _flushViewport() {
    final vp = _viewport;
    if (vp == null || !connected || vp.key == _sentViewport) return;
    _sentViewport = vp.key;
    send({'t': 'viewport', ...vp.toJson()});
  }

  // ---------------------------------------------------------------- teardown

  /// Stops all network activity at once; [dispose] may follow later, once no
  /// screen is listening any more.
  void close() {
    if (_disposed) return;
    _disposed = true;
    _rtcGen++;
    _reconnectTimer?.cancel();
    _launchTimer?.cancel();
    _vpTimer?.cancel();
    _sse?.close();
    unawaited(_closePc());
    unawaited(api.json('DELETE', '/api/session').catchError((_) => null));
  }

  @override
  void dispose() {
    close();
    renderer.srcObject = null;
    unawaited(renderer.dispose());
    super.dispose();
  }
}
