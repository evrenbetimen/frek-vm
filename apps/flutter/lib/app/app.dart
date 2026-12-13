import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';

import '../app/app_controller.dart';
import '../core/theme.dart';
import '../views/console/console_view.dart';
import '../views/failover/failover_view.dart';
import '../views/host/host_view.dart';
import '../views/peers/peers_view.dart';
import '../views/wallet/wallet_view.dart';
import 'connect_view.dart';

class PeerVpsApp extends StatefulWidget {
  /// Injected by tests; the app creates and restores its own controller.
  final AppController? controller;

  const PeerVpsApp({super.key, this.controller});

  @override
  State<PeerVpsApp> createState() => _PeerVpsAppState();
}

class _PeerVpsAppState extends State<PeerVpsApp> {
  late final AppController _controller = widget.controller ?? AppController();
  late final bool _ownsController = widget.controller == null;

  @override
  void initState() {
    super.initState();
    if (_ownsController) _controller.restore();
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      controller: _controller,
      child: MaterialApp(
        title: 'Frek VM',
        debugShowCheckedModeBanner: false,
        theme: peerVpsTheme(),
        home: const _Root(),
      ),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    return controller.connected ? const ShellView() : const ConnectView();
  }
}

class _Tab {
  final String label;
  final String subtitle;
  final IconData icon;
  final Widget view;

  const _Tab(this.label, this.subtitle, this.icon, this.view);
}

class ShellView extends StatefulWidget {
  const ShellView({super.key});

  @override
  State<ShellView> createState() => _ShellViewState();
}

class _ShellViewState extends State<ShellView> {
  int _index = 0;
  bool _initialApplied = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialApplied) return;
    _initialApplied = true;
    // Screenshot and demo hook: PEERVPS_INITIAL_VIEW=wallet opens that tab.
    if (!kDebugMode) return;
    final wanted = Platform.environment['PEERVPS_INITIAL_VIEW'];
    if (wanted == null || wanted.isEmpty) return;
    final labels = _tabs(AppScope.read(context)).map((tab) => tab.label.toLowerCase()).toList();
    final index = labels.indexOf(wanted.toLowerCase());
    if (index >= 0) _index = index;
  }

  List<_Tab> _tabs(AppController controller) {
    return [
      if (controller.caps.host) _Tab('Host', 'Provider mode', Icons.dns_outlined, const HostView()),
      const _Tab('Console', 'Renter & agents', Icons.terminal_outlined, ConsoleView()),
      const _Tab('Wallet', 'Credits & billing', Icons.account_balance_wallet_outlined, WalletView()),
      if (controller.caps.host) _Tab('Failover', 'Topology & HA', Icons.hub_outlined, FailoverView()),
      if (!controller.caps.host) _Tab('Peers', 'Node network', Icons.share_outlined, PeersView()),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    final tabs = _tabs(controller);
    final index = _index.clamp(0, tabs.length - 1);
    final wide = MediaQuery.sizeOf(context).width >= 900;

    if (!wide) {
      return Scaffold(
        appBar: AppBar(
          backgroundColor: Palette.bg,
          surfaceTintColor: Colors.transparent,
          titleSpacing: 16,
          title: Row(
            children: [
              const _Wordmark(size: 16),
              const SizedBox(width: 10),
              _NodeBadge(controller: controller, compact: true),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Switch node',
              onPressed: () => controller.disconnect(),
              icon: const Icon(Icons.link_off, size: 18, color: Palette.muted),
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: tabs[index].view,
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: index,
          backgroundColor: Palette.panel,
          indicatorColor: Palette.accent.withValues(alpha: 0.16),
          height: 62,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: [
            for (final tab in tabs)
              NavigationDestination(
                icon: Icon(tab.icon, color: Palette.muted),
                selectedIcon: Icon(tab.icon, color: Palette.accent),
                label: tab.label,
              ),
          ],
        ),
      );
    }

    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 236,
            decoration: const BoxDecoration(
              color: Palette.bg,
              border: Border(right: BorderSide(color: Palette.border)),
            ),
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(8, 10, 8, 4),
                  child: _Wordmark(size: 19),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 18),
                  child: Text(
                    controller.caps.host ? 'desktop node' : 'mobile client',
                    style: const TextStyle(fontSize: 11, color: Palette.faint),
                  ),
                ),
                for (var i = 0; i < tabs.length; i++) ...[
                  _NavItem(
                    tab: tabs[i],
                    selected: i == index,
                    onTap: () => setState(() => _index = i),
                  ),
                  const SizedBox(height: 4),
                ],
                const Spacer(),
                _NodeBadge(controller: controller),
              ],
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tabs[index].subtitle, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                            Text(tabs[index].label, style: const TextStyle(fontSize: 11.5, color: Palette.faint)),
                          ],
                        ),
                      ),
                      _LiveDot(),
                    ],
                  ),
                ),
                const Divider(),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: tabs[index].view,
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

class _Wordmark extends StatelessWidget {
  final double size;

  const _Wordmark({required this.size});

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      shaderCallback: (rect) => const LinearGradient(colors: [Palette.accent, Palette.violet]).createShader(rect),
      child: Text(
        'Frek VM',
        style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: Colors.white),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final _Tab tab;
  final bool selected;
  final VoidCallback onTap;

  const _NavItem({required this.tab, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? Palette.panelRaised : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: [
              Icon(tab.icon, size: 16, color: selected ? Palette.accent : Palette.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tab.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: selected ? Palette.text : Palette.muted,
                      ),
                    ),
                    Text(tab.subtitle, style: const TextStyle(fontSize: 10, color: Palette.faint)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NodeBadge extends StatelessWidget {
  final AppController controller;
  final bool compact;

  const _NodeBadge({required this.controller, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final health = controller.health;
    final settings = controller.settings;
    final id = health?.nodeId ?? '';
    final short = id.length > 14 ? '${id.substring(0, 14)}…' : id;
    final scheme = settings?.secure == true ? 'TLS' : 'http';
    final location = settings == null ? '' : Uri.parse(settings.baseUrl).host;
    // A relayed connection is a different thing to the operator, not just a
    // different address: the node is out there, behind a relay we do not own.
    final route = settings?.relayed == true ? 'relay ${settings!.relayNode}' : location;
    if (compact) {
      return Row(
        children: [
          const _StatusDot(),
          const SizedBox(width: 6),
          Text(short.isEmpty ? location : short, style: const TextStyle(fontSize: 11.5, color: Palette.muted)),
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Palette.panel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Palette.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _StatusDot(),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  short.isEmpty ? 'connected' : short,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: Palette.text, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '$route · $scheme${health == null ? '' : ' · ${health.hypervisor}'}',
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10, color: Palette.faint),
          ),
          const SizedBox(height: 8),
          AppButtonSmall(label: 'Switch node', onPressed: () => controller.disconnect()),
        ],
      ),
    );
  }
}

class AppButtonSmall extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;

  const AppButtonSmall({super.key, required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: Palette.muted,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(fontSize: 11),
      ),
      child: Text(label),
    );
  }
}

class _StatusDot extends StatelessWidget {
  const _StatusDot();

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppScope.of(context).live,
      builder: (context, _) {
        final connected = AppScope.of(context).live.connected;
        return Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: connected ? Palette.good : Palette.warn,
            shape: BoxShape.circle,
          ),
        );
      },
    );
  }
}

class _LiveDot extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    return AnimatedBuilder(
      animation: controller.live,
      builder: (context, _) {
        final live = controller.live;
        final text = live.metrics == null
            ? (live.connected ? 'live' : 'connecting…')
            : '${live.metrics!.cpuLoadPct.toStringAsFixed(0)} % CPU · ${live.metrics!.runningVms} guests';
        return Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: live.connected ? Palette.good : Palette.warn, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(text, style: const TextStyle(fontSize: 11, color: Palette.muted)),
          ],
        );
      },
    );
  }
}
