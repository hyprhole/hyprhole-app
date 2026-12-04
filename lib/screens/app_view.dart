import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../input.dart';
import '../models.dart';
import '../session.dart';
import '../system.dart';
import 'widgets.dart';

const _keyRowHeight = 52.0;
const _gestureBarHeight = 24.0;
const _tapSlop = 10.0;
const _longPress = Duration(milliseconds: 500);

/// Touches starting this close to the left edge are the phone's back swipe.
const _backEdge = 20.0;

/// Modifier bits understood by the daemon's `key` message.
const _ctrl = 4, _alt = 8, _super = 64;

/// The fullscreen view of one desktop window: the video stream, with touches
/// turned into pointer input and a phone keyboard turned into key input.
class AppViewScreen extends StatefulWidget {
  const AppViewScreen({super.key, required this.session, this.addr, this.thumb});
  final Session session;

  /// The window opened from its card, and that card's thumbnail.
  final String? addr;
  final Uint8List? thumb;

  @override
  State<AppViewScreen> createState() => _AppViewScreenState();
}

class _Gesture {
  _Gesture(this.pointer, this.start) : last = start;
  final int pointer;
  final Offset start;
  Offset last;
  String mode = 'pending'; // pending | scroll | done
  Timer? long;
}

class _AppViewScreenState extends State<AppViewScreen> with WidgetsBindingObserver {
  Session get s => widget.session;

  late final int _token;

  // Touch
  Size _box = Size.zero;
  final Set<int> _pointers = {};
  _Gesture? _g;
  bool _mouseDown = false;
  bool _leaving = false;

  // Real touches (setting: touch)
  final _touchIds = TouchIds();
  final Map<int, Offset> _moves = {}; // pointer → latest position, sent next frame
  bool _movesScheduled = false;
  int? _edgePointer; // a back swipe from the left edge
  Offset _edgeStart = Offset.zero;

  // The card's thumbnail, shown until the window's first frames arrive.
  late bool _thumb = widget.thumb != null;
  Timer? _thumbTimer;
  late WindowChrome? _chrome = widget.session.chrome;
  late ImeRequest? _ime = widget.session.ime;
  bool _kbdAuto = false; // opened because the app focused a text field

  // Keyboard
  final _kbdCtl = TextEditingController();
  late final FocusNode _kbdFocus = FocusNode(onKeyEvent: _onHardwareKey);
  final _diff = KbdDiff();
  bool _kbdOpen = false;
  bool _sawInset = false;
  bool _resetting = false;
  Timer? _resetTimer;
  int _mods = 0;
  String _lastText = '';
  bool _lastComposing = false;

  @override
  void initState() {
    super.initState();
    _token = s.enterAppView();
    WidgetsBinding.instance.addObserver(this);
    s.addListener(_maybeClose);
    s.addListener(_onSettings);
    s.addListener(_onSession);
    _onSession();
    _maybeClose(); // the open may already have failed
    _resetKbd();
    _kbdCtl.addListener(_onKbdChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    s.removeListener(_maybeClose);
    s.removeListener(_onSettings);
    s.removeListener(_onSession);
    _g?.long?.cancel();
    _resetTimer?.cancel();
    _thumbTimer?.cancel();
    for (final ptr in [..._touchIds.pointers]) {
      _touchEnd(ptr, Offset.zero, 'cancel');
    }
    setTaskDescription('Hyprhole', appBackground);
    s.leaveAppView(_token);
    _kbdCtl.dispose();
    _kbdFocus.dispose();
    super.dispose();
  }

  // Leaving or closing the app hands the window straight back to the PC.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused) _leave();
  }

  /// Back to Windows, handing the window back to the PC right away.
  void _leave() {
    if (_leaving) return;
    s.release();
    _toRecents();
  }

  PhoneSettings? _settings;

  void _onSettings() {
    if (!identical(s.settings, _settings) && mounted) setState(() {});
  }

  void _onSession() {
    if (!identical(s.chrome, _chrome) && mounted) setState(() => _chrome = s.chrome);
    if (!identical(s.ime, _ime) && mounted) {
      // The app focused (or left) a text field: open the matching keyboard like a native app.
      final r = s.ime;
      setState(() => _ime = r);
      if (r != null && r.show && !_kbdOpen) {
        _kbdAuto = true;
        _setKeyboard(true);
      } else if (r != null && !r.show && _kbdOpen && _kbdAuto) {
        _setKeyboard(false);
      }
    }
    // The window is on the phone and has sent frames: fade the thumbnail out. The
    // short wait lets the first frames of the newly opened window decode.
    if (_thumb && _thumbTimer == null && s.pendingOpen == null && s.activeAddr == widget.addr &&
        s.renderer.videoWidth > 0) {
      _thumbTimer = Timer(const Duration(milliseconds: 100), () {
        if (mounted) setState(() => _thumb = false);
      });
    }
    // Android recents shows the window's title and colour, like a separate app.
    for (final w in s.windows) {
      if (w.addr == s.activeAddr) setTaskDescription(w.title.isEmpty ? w.cls : w.title, s.chrome?.top ?? appBackground);
    }
  }

  void _maybeClose() {
    if (!s.closeRequested || _leaving) return;
    s.closeRequested = false;
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  // ---------------------------------------------------------------- touch → pointer

  NormPoint _norm(Offset p) =>
      normalise(p.dx, p.dy, _box.width, _box.height, s.renderer.videoWidth, s.renderer.videoHeight);

  bool get _touchMode => s.settings?.touch ?? true;

  void _touchDown(PointerDownEvent e) {
    if (e.position.dx < _backEdge && _edgePointer == null) {
      _edgePointer = e.pointer;
      _edgeStart = e.position;
      return;
    }
    final id = _touchIds.down(e.pointer);
    if (id != null) _sendTouch(id, 'down', e.localPosition);
  }

  void _touchMove(PointerMoveEvent e) {
    if (e.pointer == _edgePointer) {
      final d = e.position - _edgeStart;
      if (d.dx > 60 && d.dx > d.dy.abs()) {
        _edgePointer = null;
        Navigator.of(context).maybePop(); // back, like the system gesture
      }
      return;
    }
    if (_touchIds[e.pointer] == null) return;
    _moves[e.pointer] = e.localPosition;
    if (!_movesScheduled) {
      _movesScheduled = true;
      SchedulerBinding.instance.scheduleFrameCallback((_) {
        _movesScheduled = false;
        _moves.forEach((ptr, pos) {
          final id = _touchIds[ptr];
          if (id != null) _sendTouch(id, 'move', pos);
        });
        _moves.clear();
      });
    }
  }

  void _touchEnd(int pointer, Offset pos, String phase) {
    if (pointer == _edgePointer) _edgePointer = null;
    _moves.remove(pointer);
    final id = _touchIds.up(pointer);
    if (id != null) _sendTouch(id, phase, pos);
  }

  void _sendTouch(int id, String phase, Offset pos) {
    final p = _norm(pos);
    s.send({'t': 'touch', 'id': id, 'phase': phase, 'x': p.x.clamp(0.0, 1.0), 'y': p.y.clamp(0.0, 1.0)});
  }

  void _onDown(PointerDownEvent e) {
    if (e.kind == PointerDeviceKind.mouse) {
      s.setCursor(true);
      final p = _norm(e.localPosition);
      if (e.buttons & kSecondaryMouseButton != 0) {
        s.send({'t': 'tap', 'x': p.x, 'y': p.y, 'button': 'right'});
      } else {
        _mouseDown = true;
        s.send({'t': 'down', 'x': p.x, 'y': p.y});
      }
      return;
    }
    s.setCursor(false);
    if (_touchMode) return _touchDown(e);
    _pointers.add(e.pointer);
    if (_pointers.length > 1) {
      // A second finger: treat it as scrolling and cancel any pending tap.
      final g = _g;
      if (g != null && g.mode == 'pending') {
        g.long?.cancel();
        g.mode = 'scroll';
        final p = _norm(g.start);
        s.send({'t': 'move', 'x': p.x, 'y': p.y});
      }
      return;
    }
    final g = _Gesture(e.pointer, e.localPosition);
    g.long = Timer(_longPress, () {
      if (_g == g && g.mode == 'pending') {
        g.mode = 'done';
        final p = _norm(g.start);
        s.send({'t': 'tap', 'x': p.x, 'y': p.y, 'button': 'right'});
        HapticFeedback.mediumImpact();
      }
    });
    _g = g;
  }

  void _onMove(PointerMoveEvent e) {
    if (e.kind == PointerDeviceKind.mouse) {
      final p = _norm(e.localPosition);
      s.send({'t': 'move', 'x': p.x, 'y': p.y});
      return;
    }
    if (_touchIds[e.pointer] != null || e.pointer == _edgePointer) return _touchMove(e);
    final g = _g;
    if (g == null || e.pointer != g.pointer) return;
    final pos = e.localPosition;
    if (g.mode == 'pending' && (pos - g.start).distance > _tapSlop) {
      g.long?.cancel();
      g.mode = 'scroll';
      final p = _norm(g.start);
      s.send({'t': 'move', 'x': p.x, 'y': p.y}); // scroll whatever is under the finger
    }
    if (g.mode == 'scroll') {
      final n = _norm(pos);
      final dx = -(pos.dx - g.last.dx) / n.w;
      final dy = -(pos.dy - g.last.dy) / n.h;
      if (dx != 0 || dy != 0) s.send({'t': 'scroll', 'dx': dx, 'dy': dy});
    }
    g.last = pos;
  }

  void _onUp(PointerEvent e) {
    if (e.kind == PointerDeviceKind.mouse) {
      if (_mouseDown) {
        final p = _norm(e.localPosition);
        s.send({'t': 'up', 'x': p.x, 'y': p.y});
        _mouseDown = false;
      }
      return;
    }
    if (_touchIds[e.pointer] != null || e.pointer == _edgePointer) {
      return _touchEnd(e.pointer, e.localPosition, e is PointerUpEvent ? 'up' : 'cancel');
    }
    _pointers.remove(e.pointer);
    final g = _g;
    if (g == null || _pointers.isNotEmpty) return;
    g.long?.cancel();
    if (g.mode == 'pending' && e is PointerUpEvent) {
      final p = _norm(g.start);
      if (p.inside) s.send({'t': 'tap', 'x': p.x, 'y': p.y});
    } else if (g.mode == 'scroll') {
      s.send({'t': 'scroll_end'});
    }
    _g = null;
  }

  void _onSignal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) {
      s.setCursor(true);
      final p = _norm(e.localPosition);
      s.send({'t': 'move', 'x': p.x, 'y': p.y});
      s.send({'t': 'scroll', 'dx': e.scrollDelta.dx / p.w, 'dy': e.scrollDelta.dy / p.h});
    }
  }

  // ---------------------------------------------------------------- keyboard

  void _resetKbd() {
    _resetting = true;
    _kbdCtl.value = const TextEditingValue(
      text: KbdDiff.sentinel,
      selection: TextSelection.collapsed(offset: KbdDiff.sentinel.length),
    );
    _lastText = KbdDiff.sentinel;
    _lastComposing = false;
    _diff.reset();
    _resetting = false;
  }

  void _onKbdChanged() {
    if (_resetting) return;
    final v = _kbdCtl.value;
    final composing = v.composing.isValid && !v.composing.isCollapsed;
    if (v.text == _lastText && composing == _lastComposing) return; // selection-only change
    _lastText = v.text;
    _lastComposing = composing;
    final d = _diff.onInput(v.text, composing: composing);
    for (var i = 0; i < d.backspaces; i++) {
      s.send({'t': 'key', 'name': 'BackSpace', 'mods': 0});
    }
    _sendText(d.text);
    _resetTimer?.cancel();
    if (d.reset && d.urgent) {
      _resetKbd();
    } else if (d.reset) {
      _resetTimer = Timer(const Duration(milliseconds: 400), _resetKbd);
    }
  }

  void _sendText(String text) {
    if (text.isEmpty) return;
    final parts = text.split('\n');
    for (var i = 0; i < parts.length; i++) {
      final part = parts[i];
      if (part.isNotEmpty) {
        if (_mods != 0) {
          // With a modifier held, characters become shortcuts (Ctrl+C etc.).
          for (final ch in part.split('')) {
            final name = RegExp(r'[a-z0-9]', caseSensitive: false).hasMatch(ch) ? ch.toLowerCase() : 'space';
            s.send({'t': 'key', 'name': name, 'mods': _mods});
          }
          _clearMods();
        } else {
          s.send({'t': 'text', 's': part});
        }
      }
      if (i < parts.length - 1) _sendKey('Return');
    }
  }

  void _sendKey(String name) {
    s.send({'t': 'key', 'name': name, 'mods': _mods});
    _clearMods();
  }

  void _clearMods() {
    if (_mods != 0) setState(() => _mods = 0);
  }

  static final _hwKeys = <LogicalKeyboardKey, String>{
    LogicalKeyboardKey.arrowLeft: 'Left',
    LogicalKeyboardKey.arrowRight: 'Right',
    LogicalKeyboardKey.arrowUp: 'Up',
    LogicalKeyboardKey.arrowDown: 'Down',
    LogicalKeyboardKey.escape: 'Escape',
    LogicalKeyboardKey.tab: 'Tab',
    LogicalKeyboardKey.home: 'Home',
    LogicalKeyboardKey.end: 'End',
    LogicalKeyboardKey.pageUp: 'Page_Up',
    LogicalKeyboardKey.pageDown: 'Page_Down',
    LogicalKeyboardKey.delete: 'Delete',
  };

  KeyEventResult _onHardwareKey(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final name = _hwKeys[e.logicalKey];
    if (name != null) {
      _sendKey(name);
      return KeyEventResult.handled;
    }
    final hw = HardwareKeyboard.instance;
    final mods = (hw.isControlPressed ? _ctrl : 0) | (hw.isAltPressed ? _alt : 0) | (hw.isMetaPressed ? _super : 0);
    final ch = e.character;
    if (mods != 0 && ch != null && ch.length == 1) {
      s.send({'t': 'key', 'name': ch.toLowerCase(), 'mods': mods});
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _setKeyboard(bool on) {
    if (!on) _kbdAuto = false;
    setState(() {
      _kbdOpen = on;
      _sawInset = false;
    });
    if (on) {
      _resetKbd();
      _kbdFocus.requestFocus();
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
    } else {
      _kbdFocus.unfocus();
      _clearMods();
    }
  }

  // ---------------------------------------------------------------- layout

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    // The system keyboard was dismissed by the OS (back gesture): close ours too.
    final inset = mq.viewInsets.bottom;
    if (_kbdOpen && inset > 0) _sawInset = true;
    if (_kbdOpen && _sawInset && inset == 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _kbdOpen) _setKeyboard(false);
      });
    }
    final st = _settings = s.settings;
    final fit = st?.fitKeyboard ?? true;
    final f = st?.inset ?? 0;
    // Fit above keyboard off: the keyboard covers the window, so the round buttons
    // move up above the key row on top of the keyboard.
    final fabBottom = _kbdOpen && !fit ? inset + _keyRowHeight + 12 : 12 + _gestureBarHeight + mq.padding.bottom;
    final area = Stack(
      fit: StackFit.expand,
      children: [
        // The desktop's gap and border around the window (setting: Window borders).
        if (f > 0)
          Padding(
            padding: EdgeInsets.all(st!.gap),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: Color(st.color), width: st.border),
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.all(f),
          child: LayoutBuilder(
            builder: (context, c) {
              _box = Size(c.maxWidth, c.maxHeight);
              s.reportViewport(StreamViewport(c.maxWidth, c.maxHeight, mq.devicePixelRatio));
              return Stack(
                fit: StackFit.expand,
                children: [
                  _hero(Stack(
                    fit: StackFit.expand,
                    children: [
                      RTCVideoView(s.renderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain),
                      if (widget.thumb != null)
                        AnimatedOpacity(
                          opacity: _thumb ? 1 : 0,
                          duration: const Duration(milliseconds: 150),
                          child: Image.memory(widget.thumb!, fit: BoxFit.cover, gaplessPlayback: true),
                        ),
                    ],
                  )),
                  Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _onDown,
                    onPointerMove: _onMove,
                    onPointerUp: _onUp,
                    onPointerCancel: _onUp,
                    onPointerSignal: _onSignal,
                    onPointerHover: (e) {
                      if (e.kind == PointerDeviceKind.mouse) s.setCursor(true);
                      final p = _norm(e.localPosition);
                      s.send({'t': 'move', 'x': p.x, 'y': p.y});
                    },
                  ),
                ],
              );
            },
          ),
        ),
        ListenableBuilder(
          listenable: s,
          builder: (context, _) => s.status == null && s.connected
              ? const SizedBox.shrink()
              : IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.all(20),
                      margin: const EdgeInsets.all(32),
                      decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(16)),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(),
                          const SizedBox(height: 16),
                          Text(s.status ?? 'Reconnecting…', textAlign: TextAlign.center),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
        // Hidden field that receives the phone keyboard's input.
        Positioned(
          left: 0,
          bottom: 0,
          width: 1,
          height: 1,
          child: Opacity(
            opacity: 0,
            child: TextField(
              controller: _kbdCtl,
              focusNode: _kbdFocus,
              maxLines: null,
              keyboardType: _ime?.show == true ? _ime!.keyboardType : TextInputType.multiline,
              autocorrect: false,
              enableSuggestions: _ime?.show != true || _ime!.suggestions,
              textCapitalization: _ime?.show == true && _ime!.capitalize ? TextCapitalization.sentences : TextCapitalization.none,
              showCursor: false,
              enableInteractiveSelection: false,
              decoration: const InputDecoration.collapsed(hintText: ''),
            ),
          ),
        ),
        Positioned(
          left: 12,
          bottom: fabBottom,
          child: _GlassButton(tooltip: 'Back to windows', icon: Icons.chevron_left, onPressed: _leave),
        ),
        Positioned(
          right: 12,
          bottom: fabBottom,
          child: _GlassButton(
            tooltip: 'Keyboard',
            icon: Icons.keyboard,
            on: _kbdOpen,
            onPressed: () {
              _kbdAuto = false; // opened by hand: stays open until closed by hand
              _setKeyboard(!_kbdOpen);
            },
          ),
        ),
        // The gesture bar floats over the window's bottom edge.
        Positioned(left: 0, right: 0, bottom: 0, child: _gestureBar(context, mq.padding.bottom)),
      ],
    );
    // Bars: over the window's own top and bottom colours, or over the black frame
    // when window borders are on. Transparent either way (edge-to-edge).
    final chrome = f > 0 ? null : _chrome;
    final scaffold = Scaffold(
      backgroundColor: Colors.black,
      // Fit above keyboard: the window shrinks to the space the keyboard leaves free.
      // Off: the keyboard covers the bottom of the window and the key row sits on it.
      resizeToAvoidBottomInset: fit,
      // No SafeArea: the window fills the whole screen, like the PWA.
      body: fit
          ? Column(
              children: [
                Expanded(child: area),
                if (_kbdOpen) _keyRow(context),
              ],
            )
          : Stack(
              children: [
                Positioned.fill(child: area),
                if (_kbdOpen) Positioned(left: 0, right: 0, bottom: mq.viewInsets.bottom, child: _keyRow(context)),
              ],
            ),
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: barStyle(chrome?.top ?? 0xff000000, chrome?.bottom ?? 0xff000000),
      child: PopScope(
        // Our own buttons set _leaving first; anything else is the back gesture.
        onPopInvokedWithResult: (didPop, _) {
          if (didPop && !_leaving) HapticFeedback.mediumImpact();
        },
        child: scaffold,
      ),
    );
  }

  /// The video grows out of (and shrinks back into) the card it was opened from.
  Widget _hero(Widget child) => widget.addr == null ? child : Hero(tag: 'win-${widget.addr}', child: child);

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (text != null && text.isNotEmpty) s.paste(text);
  }

  Widget _keyRow(BuildContext context) {
    // Scrolls sideways when the keys don't fit, so none is ever clipped or squeezed.
    Widget key(Widget label, VoidCallback onTap, {String? semantics, bool mod = false, bool on = false}) => Semantics(
      label: semantics,
      button: true,
      toggled: mod ? on : null,
      excludeSemantics: semantics != null,
      child: Material(
        color: on ? kAccent : (mod ? Colors.transparent : kSurface2),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: mod && !on ? const BorderSide(color: kMuted) : BorderSide.none,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                widthFactor: 1,
                child: IconTheme(
                  data: IconThemeData(size: 20, color: on ? kBg : kText),
                  child: DefaultTextStyle.merge(
                    style: TextStyle(fontSize: 15, color: on ? kBg : kText),
                    child: label,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Widget mod(String label, int bit, {String? semantics}) =>
        key(Text(label), () => setState(() => _mods ^= bit), semantics: semantics, mod: true, on: _mods & bit != 0);
    final keys = [
      key(const Text('Esc'), () => _sendKey('Escape')),
      key(const Text('Tab'), () => _sendKey('Tab')),
      mod('Ctrl', _ctrl),
      mod('Alt', _alt),
      mod('❖', _super, semantics: 'Super'),
      key(const Text('←'), () => _sendKey('Left')),
      key(const Text('↑'), () => _sendKey('Up')),
      key(const Text('↓'), () => _sendKey('Down')),
      key(const Text('→'), () => _sendKey('Right')),
      key(const Text('Del'), () => _sendKey('Delete')),
      key(const Icon(Icons.content_paste), _paste, semantics: 'Paste'),
    ];
    return Container(
      height: _keyRowHeight,
      color: kBg,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        itemCount: keys.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) => keys[i],
      ),
    );
  }

  /// Swipe up (or tap) the bar at the bottom for Windows, like a phone's home bar.
  /// The app view always sits right above Windows, so this is a pop.
  void _toRecents() {
    if (_leaving) return;
    _leaving = true;
    Navigator.of(context).pop();
  }

  Widget _gestureBar(BuildContext context, double safeBottom) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: _toRecents,
    onVerticalDragUpdate: (d) {
      if (d.primaryDelta != null && d.primaryDelta! < -6 && !_leaving) {
        HapticFeedback.mediumImpact();
        _toRecents();
      }
    },
    child: Container(
      height: _gestureBarHeight + safeBottom,
      padding: EdgeInsets.only(bottom: safeBottom),
      child: Center(
        child: Container(
          width: 110,
          height: 4,
          decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(2)),
        ),
      ),
    ),
  );
}

/// A round floating button over the video: translucent glass, accent while [on].
class _GlassButton extends StatelessWidget {
  const _GlassButton({required this.tooltip, required this.icon, required this.onPressed, this.on = false});
  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;
  final bool on;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: ClipOval(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Material(
            color: on ? kAccent : const Color(0x8C14181E),
            shape: const CircleBorder(side: BorderSide(color: kHairline)),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: SizedBox(width: 48, height: 48, child: Icon(icon, color: on ? kBg : kText)),
            ),
          ),
        ),
      ),
    );
  }
}
