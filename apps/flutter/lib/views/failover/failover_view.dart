import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/ui.dart';

/// Overlay path to the guest's virtual IP, and the real failover controller's
/// transitions as they happen.
class FailoverView extends StatefulWidget {
  const FailoverView({super.key});

  @override
  State<FailoverView> createState() => _FailoverViewState();
}

class _FailoverViewState extends State<FailoverView> {
  Topology? _topo;
  String? _error;
  bool _busy = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    try {
      final topo = await AppScope.read(context).api.topology();
      if (!mounted) return;
      setState(() {
        _topo = topo;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _toggle(TopologyNode node) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = AppScope.read(context).api;
      final topo = node.alive ? await api.killPeer(node.id) : await api.restorePeer(node.id);
      if (mounted) setState(() => _topo = topo);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final topo = _topo;
    final controls = AppScope.of(context).caps.failoverControls;
    if (topo == null) {
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            EmptyHint(_error ?? 'Loading topology…'),
            ErrorNote(_error),
          ],
        ),
      );
    }
    return LiveBuilder(
      builder: (context, live) {
        final phases = <String, String>{for (final t in live.failovers) t.peer: t.phase};
        final active = live.routes[topo.virtualIp]?.peer ?? topo.activePeer;
        final hosts = topo.nodes.where((n) => n.role != 'client').toList();
        return SingleChildScrollView(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 900;
              final diagram = Panel(
                title: 'Overlay path to ${topo.virtualIp}',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AspectRatio(
                      aspectRatio: 700 / 400,
                      child: CustomPaint(
                        painter: _TopologyPainter(topo: topo, active: active, phases: phases),
                        child: const SizedBox.expand(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final host in hosts)
                          AppButton(
                            host.alive ? 'Kill ${host.label}' : 'Restore ${host.label}',
                            kind: host.alive ? ButtonKind.danger : ButtonKind.ghost,
                            onPressed: controls && !_busy ? () => _toggle(host) : null,
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Muted(
                      'Heartbeats every ${topo.heartbeatMs} ms; three misses mark a host down and the route flips to the standby.'
                      '${controls ? '' : ' Controls are on the host node.'}',
                    ),
                    ErrorNote(_error),
                  ],
                ),
              );
              final transitions = Panel(
                title: 'Transitions',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (live.failovers.isEmpty)
                      const EmptyHint('All peers healthy. Kill one to watch the failover.')
                    else
                      for (final t in live.failovers.reversed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 62,
                                child: Text(clockMs(t.atMs),
                                    style: const TextStyle(fontFamily: 'Menlo', fontSize: 10.5, color: Palette.faint)),
                              ),
                              Expanded(
                                child: Text(t.peer, style: const TextStyle(fontFamily: 'Menlo', fontSize: 11.5)),
                              ),
                              Text(
                                [
                                  t.phase,
                                  if (t.phase == 'suspect') '×${t.missedHeartbeats}',
                                  if (t.movedVips.isNotEmpty) '→ ${t.movedVips.join(',')}',
                                ].join(' '),
                                style: TextStyle(fontSize: 11, color: _phaseColor(t.phase)),
                              ),
                            ],
                          ),
                        ),
                  ],
                ),
              );
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: diagram),
                    const SizedBox(width: 12),
                    SizedBox(width: 340, child: transitions),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [diagram, const SizedBox(height: 12), transitions],
              );
            },
          ),
        );
      },
    );
  }
}

Color _phaseColor(String phase) => switch (phase) {
      'healthy' || 'recovered' => Palette.good,
      'suspect' => Palette.warn,
      _ => Palette.bad,
    };

class _TopologyPainter extends CustomPainter {
  final Topology topo;
  final String? active;
  final Map<String, String> phases;

  _TopologyPainter({required this.topo, required this.active, required this.phases});

  @override
  void paint(Canvas canvas, Size size) {
    final positions = <String, Offset>{
      'client': Offset(size.width * 0.17, size.height * 0.52),
      'host-b': Offset(size.width * 0.76, size.height * 0.24),
      'host-c': Offset(size.width * 0.76, size.height * 0.78),
    };
    final client = positions['client']!;
    final hosts = topo.nodes.where((n) => n.role != 'client').toList();

    // Async block replication between primary and standby.
    if (hosts.length >= 2) {
      final a = positions[hosts[0].id] ?? client;
      final b = positions[hosts[1].id] ?? client;
      _dash(canvas, a, b, Paint()..color = Palette.violet.withValues(alpha: 0.5)..strokeWidth = 1.5, 4, 6);
      _label(canvas, 'block replication', Offset(a.dx + 14, (a.dy + b.dy) / 2),
          const TextStyle(fontSize: 10, color: Palette.violet));
    }

    for (final host in hosts) {
      final p = positions[host.id] ?? client;
      final isActive = host.id == active;
      _dash(
        canvas,
        client,
        p,
        Paint()
          ..color = isActive ? Palette.accent : Palette.border
          ..strokeWidth = isActive ? 2.6 : 1.4,
        isActive ? 10 : 2,
        isActive ? 8 : 7,
      );
    }

    for (final node in topo.nodes) {
      final p = positions[node.id] ?? client;
      final phase = node.role == 'client' ? 'healthy' : (phases[node.id] ?? (node.alive ? 'healthy' : 'down'));
      final color = _phaseColor(phase);
      final isActive = node.id == active;
      final radius = math.min(size.width, size.height) * 0.105;
      canvas.drawCircle(p, radius, Paint()..color = const Color(0xFF0B1220));
      canvas.drawCircle(
        p,
        radius,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = isActive ? 4 : 2.5,
      );
      _label(canvas, node.label, p + Offset(0, -radius * 0.24),
          TextStyle(fontSize: radius * 0.26, fontWeight: FontWeight.w600, color: Palette.text),
          center: true);
      _label(canvas, node.role == 'client' ? node.endpoint : node.role, p + Offset(0, radius * 0.2),
          TextStyle(fontSize: radius * 0.19, color: Palette.muted),
          center: true);
      if (node.role != 'client') {
        _label(
          canvas,
          '${isActive ? 'serving · ' : ''}${phase == 'rerouted' || phase == 'stranded' ? 'down' : phase}',
          p + Offset(0, radius + 14),
          TextStyle(fontSize: 10.5, color: Palette.muted),
          center: true,
        );
      }
    }
  }

  void _dash(Canvas canvas, Offset a, Offset b, Paint paint, double dash, double gap) {
    final distance = (b - a).distance;
    if (distance == 0) return;
    final direction = (b - a) / distance;
    var travelled = 0.0;
    while (travelled < distance) {
      final end = math.min(travelled + dash, distance);
      canvas.drawLine(a + direction * travelled, a + direction * end, paint);
      travelled = end + gap;
    }
  }

  void _label(Canvas canvas, String text, Offset at, TextStyle style, {bool center = false}) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final offset = center ? Offset(at.dx - painter.width / 2, at.dy - painter.height / 2) : at;
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(_TopologyPainter old) =>
      old.topo != topo || old.active != active || old.phases != phases;
}
