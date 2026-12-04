import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../session.dart';
import 'widgets.dart';

/// App drawer, opened from Windows: search plus a grid of the desktop's apps.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.session});
  final Session session;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _search = TextEditingController();

  Session get s => widget.session;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  // Replace the drawer, so back from the app goes to Windows.
  void _launch(DesktopApp a) {
    FocusScope.of(context).unfocus();
    if (s.launch(a)) pushAppView(context, s, replace: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Apps'),
        actions: [IconButton(tooltip: 'Reload app list', icon: const Icon(Icons.refresh), onPressed: s.reloadApps)],
      ),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: s,
          builder: (context, _) {
            final q = _search.text.trim().toLowerCase();
            final list = s.apps.where((a) => a.matches(q)).toList();
            return Column(
              children: [
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: s.reloadApps,
                    child: GridView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                      // Tile, gap and padding (80) plus two label lines that grow with the
                      // system text size, so long names never overflow the cell.
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        mainAxisSpacing: 4,
                        crossAxisSpacing: 4,
                        mainAxisExtent: 80 + MediaQuery.textScalerOf(context).scale(34),
                      ),
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final a = list[i];
                        return Pressable(
                          radius: 16,
                          color: Colors.transparent,
                          pressedColor: kSurface,
                          onTap: () => _launch(a),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                            child: Column(
                              children: [
                                AppIcon(session: s, app: a, size: 60),
                                const SizedBox(height: 8),
                                Text(a.name,
                                    maxLines: 2,
                                    textAlign: TextAlign.center,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13, color: kText)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                // Search sits in the thumb zone, above the keyboard when it is up.
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: SizedBox(
                    height: 48,
                    child: TextField(
                      controller: _search,
                      onChanged: (_) => setState(() {}),
                      onSubmitted: (_) {
                        if (list.isNotEmpty) _launch(list.first);
                      },
                      textInputAction: TextInputAction.go,
                      textAlignVertical: TextAlignVertical.center,
                      style: const TextStyle(fontSize: 15, color: kText),
                      decoration: InputDecoration(
                        hintText: 'Search apps',
                        hintStyle: const TextStyle(color: kMuted),
                        prefixIcon: const Icon(Icons.search, color: kMuted),
                        filled: true,
                        fillColor: kSurface,
                        contentPadding: EdgeInsets.zero,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
