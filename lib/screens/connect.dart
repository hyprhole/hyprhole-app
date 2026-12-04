import 'package:material_ui/material_ui.dart';

import '../input.dart';
import '../main.dart';

class ConnectScreen extends StatefulWidget {
  const ConnectScreen({super.key, required this.state});
  final AppState state;

  @override
  State<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends State<ConnectScreen> {
  late final TextEditingController _ctl;
  String? _error;

  @override
  void initState() {
    super.initState();
    final api = widget.state.api;
    _ctl = TextEditingController(text: api == null ? '' : api.base.toString());
    _error = widget.state.error;
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _submit() {
    final uri = parseServer(_ctl.text);
    if (uri == null) {
      setState(() => _error = 'Enter an address like 192.168.1.20 or mypc.tailnet.ts.net');
      return;
    }
    widget.state.connect(uri);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.radio_button_checked, size: 56),
                const SizedBox(height: 16),
                Text('Hyprhole', style: t.headlineMedium, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text('Your desktop\'s windows, as phone apps.',
                    style: t.bodyMedium, textAlign: TextAlign.center),
                const SizedBox(height: 32),
                TextField(
                  controller: _ctl,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(
                    labelText: 'Desktop address',
                    hintText: '192.168.1.20 or https://pc.tailnet.ts.net',
                    helperText: 'Port 7878 is used when none is given',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ],
                const SizedBox(height: 20),
                FilledButton(onPressed: _submit, child: const Text('Connect')),
                if (widget.state.api != null) ...[
                  const SizedBox(height: 8),
                  TextButton(onPressed: widget.state.retry, child: const Text('Retry')),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
