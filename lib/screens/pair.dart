import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../main.dart';

class PairScreen extends StatefulWidget {
  const PairScreen({super.key, required this.state});
  final AppState state;

  @override
  State<PairScreen> createState() => _PairScreenState();
}

class _PairScreenState extends State<PairScreen> {
  final _name = TextEditingController(text: Platform.isIOS ? 'iPhone' : 'Android phone');
  final _code = TextEditingController();
  String? _pairId;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final name = _name.text.trim().isEmpty ? 'Phone' : _name.text.trim();
      final id = await widget.state.api!.pairStart(name);
      setState(() => _pairId = id);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finish() async {
    if (_busy || _code.text.length != 6) return;
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final token = await widget.state.api!.pairFinish(_pairId!, _code.text);
      await widget.state.paired(token);
    } catch (e) {
      final msg = '$e';
      setState(() {
        _error = msg;
        _code.clear();
        if (RegExp('expired|start again').hasMatch(msg)) _pairId = null;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
                const Icon(Icons.link, size: 48),
                const SizedBox(height: 16),
                Text('Connect to ${widget.state.host}', style: t.headlineSmall, textAlign: TextAlign.center),
                const SizedBox(height: 28),
                if (_pairId == null) ...[
                  TextField(
                    controller: _name,
                    decoration: const InputDecoration(labelText: 'Name for this phone', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _busy ? null : _start, child: const Text('Pair')),
                ] else ...[
                  Text('Type the 6-digit code shown on the desktop.',
                      style: t.bodyMedium, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _code,
                    autofocus: true,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    style: t.headlineMedium?.copyWith(letterSpacing: 10),
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                    onChanged: (v) {
                      if (v.length == 6) _finish();
                    },
                    decoration: const InputDecoration(border: OutlineInputBorder(), hintText: '••••••'),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: _busy ? null : _finish, child: const Text('Confirm')),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error), textAlign: TextAlign.center),
                ],
                const SizedBox(height: 24),
                TextButton(onPressed: widget.state.forget, child: const Text('Use a different desktop')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
