import 'package:material_ui/material_ui.dart';

import '../main.dart';
import '../session.dart';

/// Settings, opened from Windows. The switches are stored on the desktop, so they
/// are the same in the PWA and the Android and iOS apps.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.state, required this.session});
  final AppState state;
  final Session session;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final st = session.settings;
          if (st == null) return const Center(child: CircularProgressIndicator());
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  SwitchListTile(
                    title: const Text('Window borders'),
                    subtitle: const Text('Gaps and borders around apps, like on the desktop'),
                    value: st.borders,
                    onChanged: (v) => session.updateSettings({'borders': v}),
                  ),
                  SwitchListTile(
                    title: const Text('Fit above keyboard'),
                    subtitle: const Text('Shrink the app while typing so the keyboard never covers it'),
                    value: st.fitKeyboard,
                    onChanged: (v) => session.updateSettings({'fit_keyboard': v}),
                  ),
                ]),
              ),
              const SizedBox(height: 24),
              // Only the native app keeps a pairing to forget; the PWA uses the browser's cookie.
              ListTile(
                leading: Icon(Icons.link_off, color: scheme.error),
                title: Text('Forget this desktop', style: TextStyle(color: scheme.error)),
                onTap: () {
                  Navigator.of(context).popUntil((r) => r.isFirst);
                  state.forget();
                },
              ),
            ],
          );
        },
      ),
    );
  }
}
