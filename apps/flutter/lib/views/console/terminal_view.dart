import 'dart:async';

import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';

import '../../app/app_controller.dart';
import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/tail.dart';
import '../../core/theme.dart';

/// The guest's serial console: boot log, cloud-init and a login prompt, with
/// keystrokes forwarded to the guest.
///
/// The node exposes a bounded tail, so this polls it (fast while the user is
/// typing) and appends only what is new.
class GuestTerminal extends StatefulWidget {
  final Instance instance;

  const GuestTerminal({super.key, required this.instance});

  @override
  State<GuestTerminal> createState() => _GuestTerminalState();
}

class _GuestTerminalState extends State<GuestTerminal> {
  final Terminal _terminal = Terminal(maxLines: 4000);
  Timer? _timer;
  bool _stopped = false;
  bool _warned = false;
  bool _banner = false;
  bool _started = false;
  String _shown = '';
  DateTime _fastUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void> _sending = Future.value();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _terminal.onOutput = (data) {
      _fastUntil = DateTime.now().add(const Duration(seconds: 3));
      final api = AppScope.read(context).api;
      _sending = _sending.then((_) => api.sendConsole(widget.instance.id, data)).catchError((Object error) {
        if (!mounted || _warned) return;
        _warned = true;
        _write('\r\n\x1b[33mcannot type here: $error\x1b[0m\r\n');
      });
    };
    _write('\x1b[90mserial console of ${widget.instance.id} · click and type to log in\x1b[0m\r\n');
    _tick();
  }

  @override
  void dispose() {
    _stopped = true;
    _timer?.cancel();
    super.dispose();
  }

  void _write(String text) {
    _terminal.write(text.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n'));
  }

  Future<void> _tick() async {
    if (_stopped) return;
    try {
      final text = await AppScope.read(context).api.console(widget.instance.id);
      if (_stopped || !mounted) return;
      if (text == null) {
        if (!_banner) {
          _banner = true;
          _write("\r\n\x1b[33mThis node's hypervisor does not capture a serial console.\x1b[0m\r\n");
        }
        return;
      }
      if (text != _shown) {
        final added = consoleSuffix(_shown, text);
        if (added == null) {
          _terminal.write('\x1b[2J\x1b[H');
          _write(text);
        } else if (added.isNotEmpty) {
          _write(added);
        }
        _shown = text;
      }
    } on ApiException {
      // Instance gone or scaled to zero; keep polling quietly.
    }
    if (_stopped || !mounted) return;
    final fast = DateTime.now().isBefore(_fastUntil);
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: fast ? 150 : 1000), _tick);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Palette.bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      padding: const EdgeInsets.all(6),
      child: TerminalView(
        _terminal,
        autofocus: true,
        theme: TerminalThemes.defaultTheme,
        textStyle: const TerminalStyle(fontSize: 12.5),
      ),
    );
  }
}
