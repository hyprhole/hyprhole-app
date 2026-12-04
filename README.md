# Hyprhole (Flutter)

Native phone app for [Hyprhole](https://github.com/hyprhole/hyprhole): open your Hyprland desktop's windows on
your phone as fullscreen, phone-sized apps. It talks to the same `hyprholed` daemon
as the PWA and does the same things: the Windows screen with live thumbnails, the app
drawer, and the fullscreen app view (H.264 over WebRTC, touch and keyboard sent back as input).

> **Untested.** These apps build in CI but haven't been tested on real phones. The
> PWA served by the daemon is what's used and tested day to day; use that if in doubt.

Unlike the PWA it needs no HTTPS to install, and the pairing token is kept in the
platform keystore (`flutter_secure_storage`) and sent as `Authorization: Bearer`.

## Releases

Pushing a `v*` tag runs `.github/workflows/release.yml`, which attaches both builds to
a GitHub Release:

- **Android**: `app-release.apk`. Open it on the phone (allow installing from your
  browser/files app). It's signed with the CI runner's debug key, so uninstall the
  old app before installing a build from a different machine.
- **iPhone**: `hyprhole-unsigned.ipa`. iOS only runs signed apps, so sign and install
  it with your Apple ID using [Sideloadly](https://sideloadly.io) or
  [AltStore](https://altstore.io) from a computer, with the iPhone connected. With a
  free Apple ID the app must be re-signed every 7 days; a paid developer account
  lasts a year. On first launch, allow "Local Network" access.

## Build locally

```sh
flutter build apk --release         # → build/app/outputs/flutter-apk/app-release.apk
flutter install                     # or: adb install the APK above
flutter build ios --release         # macOS with Xcode only
```

## Use

1. Run `hyprholed` on the desktop (see the main repo's `install.sh`).
   The desktop side is tested on [Omarchy](https://omarchy.org).
2. Open the app and enter the desktop's address: a LAN IP, a Tailscale name, or a
   full URL. Port 7878 is assumed when none is given.
3. Tap **Pair** and type the 6-digit code that pops up on the desktop.

| Where | Gesture | Does |
|---|---|---|
| Windows (start screen) | tap a card | open that window on the phone (it grows out of the card) |
| App view | ‹ button, bottom left | back to Windows, and the window goes back to the PC at once |
| Windows | grid icon | app drawer |
| Windows | gear icon | settings (shared with the PWA), and "Forget this desktop" |
| App drawer | tap an app | launch it on the phone |
| App view | touch (setting "Real touch", on by default) | real touches: the app scrolls, pinch-zooms, selects and opens menus itself |
| App view | tap / long-press (Real touch off) | left / right click |
| App view | drag, one or two fingers (Real touch off) | scroll |
| App view | swipe in from the left edge | back to Windows |
| App view | keyboard button | phone keyboard plus Esc/Tab/Ctrl/Alt/Super/arrows/Del/Paste row (Paste sends the phone's clipboard) |
| App view | tap or swipe up on the bottom bar | Windows |
| App view | system back | back to Windows (the window goes back to the desktop) |
| Launcher | long-press the app icon | up to 4 open desktop windows; tap one to open it |
| Notification | tap | open its window (or Windows) |
| Any app (Android) | Share → Hyprhole | files go to the desktop's ~/Downloads; text and links are pasted into the open window, else put on the desktop clipboard |

A hardware keyboard or mouse attached to the phone also works (arrows, Ctrl/Alt
shortcuts, clicks, wheel); the desktop pointer shows in the video only while the
mouse is in use.

While a window is open it behaves like its own app: the status and navigation bar
icons follow its colours, Android's recents shows its title, text copied on the
desktop lands on the phone's clipboard, and desktop notifications show up as phone
notifications.

The settings (window borders, fit above keyboard, real touch) are stored on the desktop, so
this app and the PWA always look and behave the same. See the main repo's README.

## Code

| File | What |
|---|---|
| `lib/main.dart` | app state: stored server and token, connect → pair → Windows |
| `lib/api.dart` | REST client for `/api/*` |
| `lib/session.dart` | SSE window list, WebRTC peer connection, `ctl` data channel, open/launch state |
| `lib/input.dart` | pure helpers: touch → video coordinates, keyboard text diffing, SSE parser |
| `lib/models.dart` | data shapes from the daemon, including the shared phone settings |
| `lib/system.dart` | phone OS integration: bar style, recents entry, quick actions, notifications, share intents |
| `lib/screens/` | connect, pair, recents (Windows, the start screen), home (app drawer), settings, app view |

The protocol follows `hyprhole/src/http.rs` and `stream.rs`; the behaviour mirrors
`hyprhole/web/app.js`.

```sh
flutter analyze
flutter test
```

## License

[MIT](LICENSE)
