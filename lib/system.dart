// Phone OS integration: system bar style, the Android recents entry, launcher quick
// actions, local notifications and Android share intents.

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

import 'models.dart';

/// Background of the app's own screens (Windows etc.).
const appBackground = 0xFF0E0F13;

/// Bars over a window whose top and bottom rows are [top] and [bottom] (ARGB):
/// transparent, so the window shows through, with icons readable on those colours.
SystemUiOverlayStyle barStyle(int top, int bottom) {
  Brightness bg(int c) => ThemeData.estimateBrightnessForColor(Color(c));
  Brightness icons(int c) => bg(c) == Brightness.dark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: const Color(0x00000000),
    statusBarIconBrightness: icons(top),
    statusBarBrightness: bg(top), // iOS: the bar's background brightness
    systemNavigationBarColor: const Color(0x00000000),
    systemNavigationBarIconBrightness: icons(bottom),
    systemNavigationBarContrastEnforced: false,
  );
}

// ---------------------------------------------------------------- recents entry (Android)

const _system = MethodChannel('hyprhole/system');
String _task = '';

/// Label and colour of the app's entry in Android's recents.
void setTaskDescription(String label, int color) {
  final key = '$label/$color';
  if (!Platform.isAndroid || key == _task) return;
  _task = key;
  unawaited(_system.invokeMethod<void>('setTaskDescription', {'label': label, 'color': color}).catchError((_) {}));
}

// ---------------------------------------------------------------- quick actions

const _quick = QuickActions();
String _quickKey = '';

void initQuickActions(void Function(String addr) onOpen) {
  unawaited(_quick.initialize((type) {
    if (type.startsWith('open:')) onOpen(type.substring(5));
  }));
}

/// Launcher shortcuts for up to 4 open desktop windows.
List<ShortcutItem> shortcutsFor(List<WindowInfo> wins) => [
      for (final w in wins.take(4))
        ShortcutItem(
          type: 'open:${w.addr}',
          localizedTitle: w.title.isEmpty ? w.cls : w.title,
          icon: Platform.isAndroid ? 'ic_launcher' : null,
        ),
    ];

void updateQuickActions(List<WindowInfo> wins) {
  final items = shortcutsFor(wins);
  final key = items.map((i) => '${i.type} ${i.localizedTitle}').join('\n');
  if (key == _quickKey) return;
  _quickKey = key;
  unawaited(_quick.setShortcutItems(items).catchError((_) {}));
}

// ---------------------------------------------------------------- notifications

final _notes = FlutterLocalNotificationsPlugin();
bool _askedNotes = false;

String? _addrOf(String? payload) => payload == null || payload.isEmpty ? null : payload;

/// [onTap] gets the tapped notification's window, or null for Windows.
Future<void> initNotifications(void Function(String? addr) onTap) async {
  try {
    await _notes.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        // Asked for when the first notification arrives instead.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (r) => onTap(_addrOf(r.payload)),
    );
    final launch = await _notes.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) onTap(_addrOf(launch!.notificationResponse?.payload));
  } catch (_) {
    // No notifications on this platform.
  }
}

Future<void> showNotification(DesktopNotification n) async {
  try {
    if (!_askedNotes) {
      _askedNotes = true;
      await _notes
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _notes
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, sound: true);
    }
    await _notes.show(
      id: n.id & 0x7fffffff,
      title: n.title.isEmpty ? n.app : n.title,
      body: n.body,
      payload: n.addr ?? '',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          'desktop',
          'Desktop notifications',
          subText: n.app,
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(subtitle: n.app),
      ),
    );
  } catch (_) {}
}

// ---------------------------------------------------------------- share into the desktop (Android)

void initShare(void Function(List<SharedMediaFile>) onShare) {
  if (!Platform.isAndroid) return; // iOS would need a share extension
  ReceiveSharingIntent.instance.getMediaStream().listen(onShare, onError: (_) {});
  unawaited(ReceiveSharingIntent.instance.getInitialMedia().then(onShare, onError: (_) {}));
}

void sharesHandled() => unawaited(ReceiveSharingIntent.instance.reset().catchError((_) {}));

/// Whether a share is text (or a link) rather than a file.
bool isSharedText(SharedMediaFile f) =>
    (f.type == SharedMediaType.text || f.type == SharedMediaType.url) &&
    !(f.path.startsWith('/') && File(f.path).existsSync());
