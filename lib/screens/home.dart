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
        child: ListenableBuilder(
          listenable: s,
          builder: (context, _) {
            final q = _search.text.trim().toLowerCase();
            final list = s.apps.where((a) => a.matches(q)).toList();
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: TextField(
                    controller: _search,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) {
                      if (list.isNotEmpty) _launch(list.first);
                    },
                    textInputAction: TextInputAction.go,
                    decoration: InputDecoration(
                      hintText: 'Search apps',
                      prefixIcon: const Icon(Icons.search),
                      filled: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: s.reloadApps,
                    child: GridView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                      // Icon, gap and padding (72) plus two label lines that grow with the
                      // system text size, so long names never overflow the cell.
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 96,
                        mainAxisExtent: 72 + MediaQuery.textScalerOf(context).scale(34),
                      ),
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final a = list[i];
                        return InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => _launch(a),
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Column(
                              children: [
                                AppIcon(session: s, app: a),
                                const SizedBox(height: 8),
                                Text(a.name,
                                    maxLines: 2,
                                    textAlign: TextAlign.center,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.bodySmall),
                              ],
                            ),
                          ),
                        );
                      },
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
