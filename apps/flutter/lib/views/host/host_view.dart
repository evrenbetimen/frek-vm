import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/ui.dart';
import '../peers/peers_panel.dart';
import 'images_panel.dart';

/// Provider dashboard: what this machine rents out, its telemetry and guests.
class HostView extends StatefulWidget {
  const HostView({super.key});

  @override
  State<HostView> createState() => _HostViewState();
}

class _HostViewState extends State<HostView> {
  HostSnapshot? _snap;
  HostAllocation? _draft;
  String? _error;
  bool _saving = false;
  bool _started = false;
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final snap = await AppScope.read(context).api.host();
      if (!mounted) return;
      setState(() {
        _snap = snap;
        _draft ??= snap.allocation;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _apply() async {
    final draft = _draft;
    if (draft == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await AppScope.read(context).api.setAllocation(draft);
      await _refresh();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final snap = _snap;
    final draft = _draft;
    if (snap == null || draft == null) {
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            EmptyHint(_error ?? 'Loading host…'),
            ErrorNote(_error),
          ],
        ),
      );
    }
    return LiveBuilder(
      builder: (context, live) {
        final metrics = live.metrics;
        final temp = metrics?.cpuTempC ?? 0;
        final sla = metrics?.slaPct ?? 100;
        final earnings = live.balances[snap.collateral.provider] ?? snap.earnings;
        final left = Panel(
          title: 'Resources offered to the network',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LabeledSlider(
                label: 'Max cores',
                value: draft.maxCores.toDouble(),
                min: 1,
                max: (snap.hostCores > draft.maxCores ? snap.hostCores : draft.maxCores).toDouble(),
                divisions: (snap.hostCores > 1 ? snap.hostCores - 1 : 1),
                format: (v) => '${v.round()} / ${snap.hostCores}',
                onChanged: (v) => setState(() => _draft = draft.copyWith(maxCores: v.round())),
              ),
              LabeledSlider(
                label: 'Max RAM',
                value: draft.maxMemMib.toDouble(),
                min: 512,
                max: (snap.hostMemMib > draft.maxMemMib ? snap.hostMemMib : draft.maxMemMib + 512).toDouble(),
                divisions: 64,
                format: (v) => mib(v.round()),
                onChanged: (v) => setState(() => _draft = draft.copyWith(maxMemMib: (v / 512).round() * 512)),
              ),
              LabeledSlider(
                label: 'Max storage',
                value: draft.maxDiskGib.toDouble(),
                min: 10,
                max: (draft.maxDiskGib > 2000 ? draft.maxDiskGib.toDouble() : 2000),
                divisions: 199,
                format: (v) => '${v.round()} GiB',
                onChanged: (v) => setState(() => _draft = draft.copyWith(maxDiskGib: v.round())),
              ),
              LabeledSlider(
                label: 'Price per core',
                value: draft.pricePerCoreSec.toDouble(),
                min: 10,
                max: 2000,
                divisions: 199,
                format: (v) => perHour(v.round()),
                onChanged: (v) => setState(() => _draft = draft.copyWith(pricePerCoreSec: (v / 10).round() * 10)),
              ),
              ToggleRow(
                label: 'Offer GPU slices',
                value: draft.gpuEnabled,
                onChanged: (on) => setState(() => _draft = draft.copyWith(gpuEnabled: on)),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Muted('Hypervisor: ${snap.hypervisor}')),
                  AppButton(
                    _saving ? 'Applying…' : 'Apply',
                    kind: ButtonKind.primary,
                    onPressed: _saving ? null : _apply,
                  ),
                ],
              ),
              ErrorNote(_error),
            ],
          ),
        );

        final right = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 190,
                  child: StatTile(
                    label: 'CPU temperature',
                    value: temp > 0 ? '${temp.toStringAsFixed(1)} °C' : 'n/a',
                    tone: temp > 85 ? Tone.bad : (temp > 70 ? Tone.warn : Tone.neutral),
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: StatTile(
                    label: 'SLA (30 d)',
                    value: percent(sla),
                    tone: sla >= 99.9 ? Tone.good : (sla >= 99 ? Tone.warn : Tone.bad),
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: StatTile(
                    label: 'Collateral',
                    value: '${credits(snap.collateral.locked, 0)} cr',
                    hint: snap.collateral.eligible
                        ? 'eligible (min ${credits(snap.collateral.minimum, 0)})'
                        : 'below minimum ${credits(snap.collateral.minimum, 0)}',
                    tone: snap.collateral.eligible ? Tone.good : Tone.bad,
                  ),
                ),
                SizedBox(
                  width: 190,
                  child: StatTile(
                    label: 'Earnings',
                    value: '${credits(earnings)} cr',
                    hint: 'provider balance, settled per second',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Panel(
                    title: 'CPU load${metrics == null ? '' : ' · ${metrics.cpuLoadPct.round()} %'}',
                    child: Sparkline(values: live.cpuHistory, maxValue: 100),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Panel(
                    title: 'Network${metrics == null ? '' : ' · ${bytesPerSec(metrics.netBps)}'}',
                    child: Sparkline(values: live.netHistory, color: Palette.violet),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Panel(
              title: 'Guest MicroVMs · ${snap.vms.length}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (snap.vms.isEmpty)
                    const EmptyHint('No guests yet. Deploy one from the Console against “this-machine”.')
                  else ...[
                    TableRowLayout(
                      padding: const EdgeInsets.only(bottom: 6),
                      cells: [
                        headerCell('VM'),
                        headerCell('Image', flex: 2),
                        headerCell('Cores'),
                        headerCell('RAM'),
                        headerCell('Accel', flex: 2),
                        headerCell('State'),
                      ],
                    ),
                    for (final vm in snap.vms)
                      Container(
                        decoration: const BoxDecoration(border: Border(top: BorderSide(color: Palette.border))),
                        child: TableRowLayout(
                          cells: [
                            cell(vm.id.length > 8 ? vm.id.substring(0, 8) : vm.id, mono: true),
                            cell(vm.spec.image, flex: 2),
                            cell(vm.placement.pinnedCores.join(','), mono: true),
                            cell(mib(vm.placement.memMib)),
                            cell(
                              vm.placement.accelerator == null
                                  ? '—'
                                  : '${vm.placement.accelerator!.slices}× ${vm.placement.accelerator!.deviceId}',
                              flex: 2,
                            ),
                            cell(vm.state, color: vm.state == 'running' ? Palette.good : Palette.muted),
                          ],
                        ),
                      ),
                  ],
                  const SizedBox(height: 8),
                  Muted('Free: ${snap.freeCores} cores · ${mib(snap.freeMemMib)} · ${snap.freeDiskGib} GiB'),
                ],
              ),
            ),
            if (snap.hypervisorNote != null) ...[
              const SizedBox(height: 12),
              Panel(
                title: 'Real VMs are off',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Guests are simulated because QEMU was not found. Install it and restart the node:',
                      style: TextStyle(fontSize: 12.5, color: Palette.text),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: Palette.bg, borderRadius: BorderRadius.circular(6)),
                      child: const SelectableText('brew install qemu',
                          style: TextStyle(fontFamily: 'Menlo', fontSize: 11.5, color: Palette.accent)),
                    ),
                    const SizedBox(height: 6),
                    Muted(snap.hypervisorNote!),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            PeersPanel(controls: AppScope.of(context).caps.host),
            const SizedBox(height: 12),
            ImagesPanel(canImport: AppScope.of(context).caps.imageImport),
          ],
        );

        return SingleChildScrollView(
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 1020) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 340, child: left),
                    const SizedBox(width: 14),
                    Expanded(child: right),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [left, const SizedBox(height: 12), right],
              );
            },
          ),
        );
      },
    );
  }
}
