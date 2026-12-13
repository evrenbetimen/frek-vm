import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_controller.dart';
import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/ui.dart';
import 'terminal_view.dart';

class _Template {
  final String image;
  final String name;
  final String blurb;
  final String accelerator;
  final bool iso;
  final bool windows;

  const _Template({
    required this.image,
    required this.name,
    required this.blurb,
    this.accelerator = 'none',
    this.iso = false,
    this.windows = false,
  });
}

const _templates = [
  _Template(image: 'ubuntu-24.04', name: 'Ubuntu 24.04', blurb: 'Minimal server'),
  _Template(image: 'ubuntu-22.04', name: 'Ubuntu 22.04', blurb: 'Previous LTS'),
  _Template(image: 'debian-13', name: 'Debian 13', blurb: 'Stable base'),
  _Template(image: 'ubuntu-24.04-cuda', name: 'Ubuntu + CUDA', blurb: 'Drivers + toolkit', accelerator: 'gpu'),
  _Template(image: 'vllm-llama', name: 'vLLM inference', blurb: 'OpenAI-compatible LLM server', accelerator: 'gpu'),
  _Template(image: 'npu-runtime', name: 'NPU runtime', blurb: 'ONNX on edge NPUs', accelerator: 'npu'),
];

const _ram = [1024, 2048, 4096, 8192, 16384, 32768];
const _disk = [10, 20, 40, 80, 160];
const _maxPrices = [5, 25, 100, 500];
const _vrams = [0, 8, 12, 24, 40];

class ConsoleView extends StatefulWidget {
  const ConsoleView({super.key});

  @override
  State<ConsoleView> createState() => _ConsoleViewState();
}

class _ConsoleViewState extends State<ConsoleView> {
  _Template _template = _templates.first;
  List<_Template> _local = [];
  int _vcpus = 2;
  int _memMib = 4096;
  int _diskGib = 20;
  int _minVramGib = 0;
  int _maxPerHour = 100;
  List<Offer> _offers = [];
  String? _selectedOffer;
  List<Instance> _instances = [];
  Instance? _shell;
  String? _account;
  int? _initialBalance;
  String? _error;
  bool _busy = false;
  bool _started = false;
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _loadOffers();
    _loadInstances();
    _loadImages();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      _loadInstances();
      _loadImages();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadOffers() async {
    try {
      final offers = await AppScope.read(context).api.offers(
            sort: 'price',
            maxPricePerHour: _maxPerHour * microsPerCredit,
            minVcpus: _vcpus,
            minMemMib: _memMib,
            minVramMib: _minVramGib > 0 ? _minVramGib * 1024 : null,
            accelerator: _template.accelerator,
          );
      if (!mounted) return;
      setState(() {
        _offers = offers;
        _selectedOffer = offers.any((o) => o.id == _selectedOffer) ? _selectedOffer : (offers.isEmpty ? null : offers.first.id);
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _loadInstances() async {
    try {
      final api = AppScope.read(context).api;
      final results = await Future.wait([api.instances(), api.account()]);
      final instances = results[0] as List<Instance>;
      final wallet = results[1] as AccountSummary;
      if (!mounted) return;
      setState(() {
        _instances = instances;
        _account = wallet.account;
        _initialBalance = wallet.balance;
        if (_shell == null && kDebugMode) {
          // Screenshot/demo hook: open the terminal on this instance.
          final wanted = Platform.environment['PEERVPS_OPEN_INSTANCE'];
          for (final instance in instances) {
            if (instance.id == wanted) _shell = instance;
          }
        }
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _loadImages() async {
    try {
      final images = await AppScope.read(context).api.images();
      if (!mounted) return;
      final builtIn = _templates.map((t) => t.image).toSet();
      setState(() {
        _local = [
          for (final image in images.installed)
            if (!builtIn.contains(image.name))
              _Template(
                image: image.name,
                name: image.name,
                blurb: image.kind == 'iso'
                    ? (image.iso?.windows == true ? 'Windows installer' : 'Installer ISO')
                    : 'Custom disk',
                iso: image.kind == 'iso',
                windows: image.iso?.windows ?? false,
              ),
        ];
      });
    } on ApiException {
      // The console still works for catalog templates.
    }
  }

  void _pick(_Template template) {
    setState(() {
      _template = template;
      if (template.windows) {
        if (_memMib < 4096) _memMib = 4096;
        if (_diskGib < 80) _diskGib = 80;
      }
    });
    _loadOffers();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      await _loadInstances();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return;
  }

  Future<void> _deploy() async {
    final offer = _selectedOffer;
    if (offer == null) {
      setState(() => _error = 'pick an offer');
      return;
    }
    await _run(() async {
      final spec = VmSpec(
        vcpus: _vcpus,
        memMib: _memMib,
        diskGib: _diskGib,
        image: _template.image,
        accelerator: _template.accelerator == 'none'
            ? null
            : AcceleratorRequest(kind: _template.accelerator, slices: 1),
      );
      final instance = await AppScope.read(context).api.deploy(offer, spec);
      if (mounted) setState(() => _shell = instance);
    });
  }

  @override
  Widget build(BuildContext context) {
    return LiveBuilder(
      builder: (context, live) {
        final balance = (_account == null ? null : live.balances[_account]) ?? _initialBalance;
        return SingleChildScrollView(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 980;
              final picker = _templatePanel();
              final size = _sizePanel();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: picker),
                        const SizedBox(width: 12),
                        SizedBox(width: 360, child: size),
                      ],
                    )
                  else ...[
                    picker,
                    const SizedBox(height: 12),
                    size,
                  ],
                  const SizedBox(height: 12),
                  _offersPanel(balance),
                  const SizedBox(height: 12),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _instancesPanel()),
                        const SizedBox(width: 12),
                        Expanded(child: _terminalPanel()),
                      ],
                    )
                  else ...[
                    _instancesPanel(),
                    const SizedBox(height: 12),
                    SizedBox(height: 340, child: _terminalPanel()),
                  ],
                  if (_error != null) ErrorNote(_error),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _templatePanel() {
    return Panel(
      title: '1 · Template',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final template in [..._templates, ..._local])
                _TemplateCard(
                  template: template,
                  selected: template.image == _template.image,
                  onTap: () => _pick(template),
                ),
            ],
          ),
          if (_template.iso) ...[
            const SizedBox(height: 8),
            Text(
              'Boots the installer with a blank disk. Open its screen from the instance list to finish setup'
              '${_template.windows ? '; Windows signs in the user shown there and turns on Remote Desktop.' : '.'}',
              style: const TextStyle(fontSize: 11, color: Palette.muted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sizePanel() {
    return Panel(
      title: '2 · Size',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Picker<int>(
            label: 'vCPU',
            options: const [1, 2, 4, 8, 16],
            value: _vcpus,
            format: (v) => '$v',
            onChanged: (v) {
              setState(() => _vcpus = v);
              _loadOffers();
            },
          ),
          _Picker<int>(
            label: 'RAM',
            options: _ram,
            value: _memMib,
            format: (v) => mib(v),
            onChanged: (v) {
              setState(() => _memMib = v);
              _loadOffers();
            },
          ),
          _Picker<int>(
            label: 'Disk',
            options: _disk,
            value: _diskGib,
            format: (v) => '$v GiB',
            onChanged: (v) => setState(() => _diskGib = v),
          ),
          _Picker<int>(
            label: 'Min VRAM',
            options: _vrams,
            value: _minVramGib,
            format: (v) => v == 0 ? 'any' : '$v GiB',
            onChanged: (v) {
              setState(() => _minVramGib = v);
              _loadOffers();
            },
          ),
          _Picker<int>(
            label: 'Max price',
            options: _maxPrices,
            value: _maxPerHour,
            format: (v) => '$v cr/h',
            onChanged: (v) {
              setState(() => _maxPerHour = v);
              _loadOffers();
            },
          ),
        ],
      ),
    );
  }

  Widget _offersPanel(int? balance) {
    return Panel(
      title: '3 · Offers · ${_offers.length}',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Wallet ${balance == null ? '…' : '${credits(balance)} cr'}',
              style: const TextStyle(fontSize: 11.5, color: Palette.muted)),
          const SizedBox(width: 12),
          AppButton(
            'Deploy',
            kind: ButtonKind.primary,
            onPressed: _busy || _selectedOffer == null ? null : _deploy,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TableRowLayout(
            padding: const EdgeInsets.only(bottom: 6),
            cells: [
              const SizedBox(width: 24),
              headerCell('Offer', flex: 2),
              headerCell('Region'),
              headerCell('Compute', flex: 2),
              headerCell('Accelerator', flex: 2),
              headerCell('SLA'),
              headerCell('Price', align: TextAlign.right),
            ],
          ),
          for (final offer in _offers)
            Container(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: Palette.border))),
              child: TableRowLayout(
                color: offer.id == _selectedOffer ? const Color(0x0D22D3EE) : null,
                onTap: () => setState(() => _selectedOffer = offer.id),
                cells: [
                  SizedBox(
                    width: 24,
                    child: Icon(
                      offer.id == _selectedOffer ? Icons.radio_button_checked : Icons.radio_button_off,
                      size: 14,
                      color: offer.id == _selectedOffer ? Palette.accent : Palette.faint,
                    ),
                  ),
                  cell(offer.id, flex: 2, mono: true),
                  cell(offer.region),
                  cell('${offer.vcpus} vCPU · ${mib(offer.memMib)}', flex: 2),
                  cell(
                    offer.acceleratorModel == null ? '—' : '${offer.acceleratorModel} · ${mib(offer.vramMib)}',
                    flex: 2,
                  ),
                  cell('${offer.slaPct.toStringAsFixed(2)}%'),
                  cell(perHour(offer.pricePerSec), align: TextAlign.right, mono: true),
                ],
              ),
            ),
          if (_offers.isEmpty) const EmptyHint('No offer matches. Loosen the size or price filters.'),
        ],
      ),
    );
  }

  Widget _instancesPanel() {
    final active = _instances.where((i) => !i.terminated).length;
    return Panel(
      title: 'Instances · $active active',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final instance in _instances)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: Palette.border))),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(instance.id,
                            style: const TextStyle(fontFamily: 'Menlo', fontSize: 11.5), overflow: TextOverflow.ellipsis),
                        Text(
                          '${instance.spec.image} · ${instance.host ?? instance.virtualIp} · ${perHour(instance.pricePerSec)} · ${instance.state}',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: instance.running ? Palette.muted : Palette.faint,
                          ),
                        ),
                        if (!instance.terminated)
                          _AccessLine(key: ValueKey(instance.id), instance: instance),
                      ],
                    ),
                  ),
                  if (!instance.terminated)
                    Wrap(
                      spacing: 4,
                      children: [
                        AppButton(
                          'Shell',
                          compact: true,
                          onPressed: instance.running ? () => setState(() => _shell = instance) : null,
                        ),
                        AppButton(
                          instance.running ? 'Scale to 0' : 'Resume',
                          compact: true,
                          onPressed: _busy
                              ? null
                              : () => _run(() async {
                            await AppScope.read(context).api.scale(instance.id, instance.running ? 0 : 1);
                          }),
                        ),
                        AppButton(
                          'Terminate',
                          compact: true,
                          kind: ButtonKind.danger,
                          onPressed: _busy ? null : () => _confirmTerminate(instance),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          if (_instances.isEmpty) const EmptyHint('Nothing deployed yet.'),
        ],
      ),
    );
  }

  Future<void> _confirmTerminate(Instance instance) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Palette.panel,
        title: const Text('Terminate instance?'),
        content: Text('${instance.id} stops for good; its disk is removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Terminate')),
        ],
      ),
    );
    if (confirmed == true) {
      await _run(() async {
        await AppScope.read(context).api.terminate(instance.id);
      });
    }
  }

  Widget _terminalPanel() {
    final shell = _shell;
    return Panel(
      title: shell == null ? 'SSH' : 'SSH · ${shell.virtualIp}',
      child: shell == null
          ? const EmptyHint('Open a shell on a running instance.')
          : SizedBox(height: 320, child: GuestTerminal(instance: shell)),
    );
  }
}

class _TemplateCard extends StatelessWidget {
  final _Template template;
  final bool selected;
  final VoidCallback onTap;

  const _TemplateCard({required this.template, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 178,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: selected ? const Color(0x1522D3EE) : Palette.bg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? Palette.accent : Palette.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(template.name, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            Text(template.blurb, style: const TextStyle(fontSize: 10.5, color: Palette.muted)),
            if (template.accelerator != 'none') ...[
              const SizedBox(height: 3),
              Text(template.accelerator.toUpperCase(),
                  style: const TextStyle(fontSize: 9, letterSpacing: 0.5, color: Palette.violet)),
            ],
            if (template.iso) ...[
              const SizedBox(height: 3),
              const Text('INSTALLER', style: TextStyle(fontSize: 9, letterSpacing: 0.5, color: Palette.warn)),
            ],
          ],
        ),
      ),
    );
  }
}

class _Picker<T> extends StatelessWidget {
  final String label;
  final List<T> options;
  final T value;
  final String Function(T) format;
  final ValueChanged<T> onChanged;

  const _Picker({required this.label, required this.options, required this.value, required this.format, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(width: 76, child: Text(label, style: const TextStyle(fontSize: 11.5, color: Palette.muted))),
          Expanded(
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              alignment: WrapAlignment.end,
              children: [
                for (final option in options)
                  InkWell(
                    onTap: () => onChanged(option),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                      decoration: BoxDecoration(
                        color: option == value ? Palette.accent : Palette.panelRaised,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        format(option),
                        style: TextStyle(
                          fontFamily: 'Menlo',
                          fontSize: 10.5,
                          color: option == value ? Palette.bg : Palette.text,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// How to reach a guest: SSH for cloud images; screen and Remote Desktop for
/// ISO installs.
class _AccessLine extends StatefulWidget {
  final Instance instance;

  const _AccessLine({super.key, required this.instance});

  @override
  State<_AccessLine> createState() => _AccessLineState();
}

class _AccessLineState extends State<_AccessLine> {
  GuestAccess? _access;
  bool _loaded = false;
  bool _copied = false;
  String? _error;

  /// Bumped per fetch so a slow answer for a previous instance is dropped.
  int _request = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    _load();
  }

  @override
  void didUpdateWidget(_AccessLine old) {
    super.didUpdateWidget(old);
    // Access details belong to one guest: never reuse them for another, even
    // if a caller forgets the key.
    if (old.instance.id == widget.instance.id) return;
    setState(() {
      _access = null;
      _loaded = false;
    });
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final access = await AppScope.read(context).api.access(widget.instance.id);
      if (!mounted || request != _request) return;
      setState(() => _access = access);
    } on ApiException {
      // No access info (mock backend or the instance is gone).
    }
  }

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    setState(() => _copied = true);
    Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  bool get _localNode {
    final host = AppScope.read(context).settings?.origin.host;
    return host == '127.0.0.1' || host == 'localhost' || host == '::1';
  }

  Future<void> _openScreen(String display) async {
    setState(() => _error = null);
    final uri = Uri.tryParse(display);
    if (uri == null || !await launchUrl(uri)) {
      if (mounted) setState(() => _error = 'no VNC viewer for $display');
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = _access;
    if (access == null) return const SizedBox.shrink();
    final caps = AppScope.of(context).caps;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Wrap(
        spacing: 8,
        runSpacing: 3,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (access.windows) const Muted('Remote Desktop', size: 10.5),
          InkWell(
            onTap: () => _copy(access.command),
            child: Text(
              access.command,
              style: const TextStyle(fontFamily: 'Menlo', fontSize: 10.5, color: Palette.accent),
            ),
          ),
          if (_copied) const Text('copied', style: TextStyle(fontSize: 10, color: Palette.good)),
          if (access.user.isNotEmpty)
            Text('user ${access.user}', style: const TextStyle(fontSize: 10.5, color: Palette.muted)),
          if (access.password != null)
            Text('password ${access.password}', style: const TextStyle(fontSize: 10.5, color: Palette.muted)),
          if (access.user.isEmpty) const Muted('login is set during installation', size: 10.5),
          if (access.display != null) ...[
            if (caps.openScreen && _localNode)
              InkWell(
                onTap: () => _openScreen(access.display!),
                child: Text('Open screen', style: const TextStyle(fontSize: 10.5, color: Palette.warn)),
              )
            else
              InkWell(
                onTap: () => _copy(access.display!),
                child: Text(access.display!, style: const TextStyle(fontSize: 10.5, color: Palette.warn)),
              ),
            if (access.displayPassword != null)
              Text('screen password ${access.displayPassword}',
                  style: const TextStyle(fontSize: 10.5, color: Palette.muted)),
          ],
          if (_error != null) Text(_error!, style: const TextStyle(fontSize: 10.5, color: Palette.bad)),
        ],
      ),
    );
  }
}
