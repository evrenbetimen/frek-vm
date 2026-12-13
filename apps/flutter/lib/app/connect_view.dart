import 'package:flutter/material.dart';

import '../app/app_controller.dart';
import '../core/pair.dart';
import '../core/theme.dart';
import '../widgets/ui.dart';

/// Pairing screen: one node, reached by URL + token, or by the pairing link
/// `peervps serve --tls` prints.
class ConnectView extends StatefulWidget {
  const ConnectView({super.key});

  @override
  State<ConnectView> createState() => _ConnectViewState();
}

class _ConnectViewState extends State<ConnectView> {
  final _link = TextEditingController();
  final _url = TextEditingController();
  final _token = TextEditingController();
  final _pin = TextEditingController();
  String? _localError;
  bool _obscureToken = true;
  bool _touched = false;

  bool _prefilled = false;
  String? _relayNode;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = AppScope.read(context);
    final saved = controller.settings;
    if (!_prefilled) {
      _prefilled = true;
      if (saved == null) {
        if (controller.caps.host) _url.text = 'http://127.0.0.1:7070';
        return;
      }
    }
    // A failed automatic reconnect leaves the form showing the saved node so
    // the user can retry it once the node is back.
    if (saved != null && !_touched && _url.text != saved.baseUrl) {
      _url.text = saved.baseUrl;
      _token.text = saved.token;
      _pin.text = saved.pin ?? '';
      _relayNode = saved.relayNode;
    }
  }

  @override
  void dispose() {
    _link.dispose();
    _url.dispose();
    _token.dispose();
    _pin.dispose();
    super.dispose();
  }

  void _applyLink(String raw) {
    if (!raw.trim().startsWith('peervps://')) return;
    try {
      final settings = ConnectionSettings.parse(raw);
      setState(() {
        _url.text = settings.baseUrl;
        _token.text = settings.token;
        _pin.text = settings.pin ?? '';
        _relayNode = settings.relayNode;
        _localError = null;
      });
    } on FormatException catch (e) {
      setState(() => _localError = e.message);
    }
  }

  Future<void> _connect() async {
    setState(() => _localError = null);
    final url = _url.text.trim();
    final token = _token.text.trim();
    if (url.isEmpty) {
      setState(() => _localError = 'enter the node URL');
      return;
    }
    if (token.isEmpty) {
      setState(() => _localError = 'enter the API token from the pairing link');
      return;
    }
    final settings = ConnectionSettings(
      baseUrl: ConnectionSettings.normalizeBaseUrl(url),
      token: token,
      pin: _pin.text.trim().isEmpty ? null : ConnectionSettings.normalizePin(_pin.text),
      relayNode: _relayNode,
    );
    await AppScope.of(context).connect(settings);
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final desktop = controller.caps.host;
    final error = _localError ?? controller.error;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Frek VM',
                  style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: Palette.text),
                ),
                const SizedBox(height: 4),
                Text(
                  desktop
                      ? 'Connect to a Frek VM node on this machine or over the network.'
                      : 'Pair with your Frek VM node to rent from it.',
                  style: const TextStyle(fontSize: 13, color: Palette.muted),
                ),
                const SizedBox(height: 20),
                Panel(
                  title: 'Pairing link',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _link,
                        maxLines: 2,
                        minLines: 1,
                        style: const TextStyle(fontFamily: 'Menlo', fontSize: 12),
                        decoration: const InputDecoration(hintText: 'peervps://192.168.1.20:7070?token=…&pin=sha256:…'),
                        onChanged: (value) {
                          _touched = true;
                          _applyLink(value);
                        },
                      ),
                      const SizedBox(height: 6),
                      const Muted('`peervps serve --tls` prints this line; it carries the token and the certificate pin.'),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Panel(
                  title: 'Node',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const _FieldLabel('Server URL'),
                      TextField(
                        controller: _url,
                        style: const TextStyle(fontFamily: 'Menlo', fontSize: 12.5),
                        decoration: const InputDecoration(hintText: 'http://127.0.0.1:7070'),
                        onChanged: (_) => setState(() {
                          _touched = true;
                          // A typed address is a node, not a relay target.
                          _relayNode = null;
                        }),
                        onSubmitted: (_) => _connect(),
                      ),
                      const SizedBox(height: 10),
                      const _FieldLabel('API token'),
                      TextField(
                        controller: _token,
                        obscureText: _obscureToken,
                        onChanged: (_) => _touched = true,
                        style: const TextStyle(fontFamily: 'Menlo', fontSize: 12.5),
                        decoration: InputDecoration(
                          hintText: 'pvps_…',
                          suffixIcon: IconButton(
                            icon: Icon(_obscureToken ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 16),
                            onPressed: () => setState(() => _obscureToken = !_obscureToken),
                          ),
                        ),
                        onSubmitted: (_) => _connect(),
                      ),
                      const SizedBox(height: 10),
                      const _FieldLabel('Certificate pin (optional)'),
                      TextField(
                        controller: _pin,
                        style: const TextStyle(fontFamily: 'Menlo', fontSize: 12.5),
                        decoration: const InputDecoration(hintText: 'sha256:…'),
                        onChanged: (_) => _touched = true,
                        onSubmitted: (_) => _connect(),
                      ),
                      if (_relayNode != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'through the relay at ${_url.text.trim()} → node $_relayNode',
                          style: const TextStyle(fontSize: 10.5, color: Palette.accent),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              desktop
                                  ? 'Local node: `peervps serve` prints the key for this run.'
                                  : 'Pair with the link `peervps serve --tls` prints.',
                              style: const TextStyle(fontSize: 10.5, color: Palette.faint),
                            ),
                          ),
                          const SizedBox(width: 12),
                          AppButton(
                            controller.connecting ? 'Connecting…' : 'Connect',
                            kind: ButtonKind.primary,
                            onPressed: controller.connecting ? null : _connect,
                          ),
                        ],
                      ),
                      ErrorNote(error),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;

  const _FieldLabel(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Text(text.toUpperCase(), style: const TextStyle(fontSize: 10, letterSpacing: 0.5, color: Palette.faint)),
      );
}
