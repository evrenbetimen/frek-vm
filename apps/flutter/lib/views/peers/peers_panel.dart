import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_controller.dart';
import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/ui.dart';

/// Other PeerVPS machines this node rents from and to.
///
/// `controls: false` is the renter client: the list and its status stay
/// visible, but trust changes are a host decision.
class PeersPanel extends StatefulWidget {
  final bool controls;
  final bool embedded;

  const PeersPanel({super.key, required this.controls, this.embedded = false});

  @override
  State<PeersPanel> createState() => _PeersPanelState();
}

class _PeersPanelState extends State<PeersPanel> {
  PeerOverview? _view;
  final _address = TextEditingController();
  final _relay = TextEditingController();
  Timer? _timer;
  bool _busy = false;
  String? _error;
  bool _copied = false;

  bool _started = false;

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
    _address.dispose();
    _relay.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final view = await AppScope.of(context).api.peers();
      if (!mounted) return;
      setState(() {
        _view = view;
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.code == 'unsupported' ? 'Peering is off; restart the node with --peer-listen.' : e.toString());
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      await _refresh();
    } on ApiException catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _copy(String? text) {
    if (text == null || text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    setState(() => _copied = true);
    Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).api;
    final view = _view;
    final unavailable = _error != null && _error!.contains('Peering is off');
    final content = view == null
        ? (Panel(
            title: 'Peers',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                EmptyHint(
                  _error == null
                      ? 'Loading peers…'
                      : unavailable
                          ? 'Peering is off on this node; restart it with --peer-listen to rent across machines.'
                          : 'Could not load peers.',
                ),
                if (!unavailable) ErrorNote(_error),
              ],
            ),
          ))
        : _buildView(api, view);
    return widget.embedded ? content : content;
  }

  Widget _buildView(NodeApi api, PeerOverview view) {
    final pending = view.peers.where((p) => p.status == 'pending').toList();
    final others = view.peers.where((p) => p.status != 'pending').toList();
    return Panel(
      title: 'Peers · ${others.length}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Give this to another Frek VM node on this network', style: TextStyle(fontSize: 11, color: Palette.muted)),
          const SizedBox(height: 2),
          if (view.invite != null && view.invite!.isNotEmpty)
            InkWell(
              onTap: () => _copy(view.invite),
              child: Text(view.invite!, style: const TextStyle(fontFamily: 'Menlo', fontSize: 11.5, color: Palette.accent)),
            )
          else
            const EmptyHint('not accepting peers (restart the node with --peer-listen)'),
          if (_copied) const Text('copied', style: TextStyle(fontSize: 10, color: Palette.good)),
          const SizedBox(height: 10),
          if (widget.controls) ...[
            ToggleRow(
              label: 'Reachable from other networks',
              value: view.internet.state != 'off',
              onChanged: _busy ? (_) {} : (on) => _run(() async => api.setInternet(on)),
            ),
            _internetLine(api, view),
            const SizedBox(height: 8),
            _relayBox(api, view),
            if (view.nearby.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('On this network', style: TextStyle(fontSize: 11, color: Palette.muted)),
              for (final nearby in view.nearby)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(nearby.id, style: const TextStyle(fontFamily: 'Menlo', fontSize: 11.5)),
                      ),
                      AppButton('Add', compact: true, onPressed: _busy ? null : () => _run(() async => api.addPeer(nearby.invite))),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _address,
                    style: const TextStyle(fontFamily: 'Menlo', fontSize: 11.5),
                    decoration: const InputDecoration(hintText: 'pv-…@192.168.1.20:7071'),
                    onSubmitted: (_) => _addPeer(api),
                  ),
                ),
                const SizedBox(width: 8),
                AppButton('Add peer', onPressed: _busy ? null : () => _addPeer(api)),
              ],
            ),
            if (pending.isNotEmpty) const SizedBox(height: 8),
            for (final peer in pending)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0x0D22D3EE),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0x4D22D3EE)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(peer.id, style: const TextStyle(fontFamily: 'Menlo', fontSize: 11.5)),
                          Text(
                            'wants to rent from you${peer.address == null ? '' : ' · ${peer.address}'}',
                            style: const TextStyle(fontSize: 10.5, color: Palette.muted),
                          ),
                        ],
                      ),
                    ),
                    AppButton('Approve', onPressed: _busy ? null : () => _run(() async => api.approvePeer(peer.id))),
                    const SizedBox(width: 6),
                    AppButton('Ignore', onPressed: _busy ? null : () => _run(() async => api.removePeer(peer.id))),
                  ],
                ),
              ),
          ] else
            const EmptyHint('Peer trust is managed on the node itself; this client can rent from them.'),
          const SizedBox(height: 6),
          for (final peer in others) _peerRow(api, peer),
          if (others.isEmpty) const EmptyHint('No peers yet. Add another machine by its invite; its offers show up in Console.'),
          ErrorNote(_error),
        ],
      ),
    );
  }

  Widget _internetLine(NodeApi api, PeerOverview view) {
    final status = view.internet;
    switch (status.state) {
      case 'off':
        return const Text(
          'Off: only machines on this network can add this one. Turning it on asks the router (UPnP) to forward a port here.',
          style: TextStyle(fontSize: 10.5, color: Palette.faint),
        );
      case 'checking':
        return const Text('Asking the router…', style: TextStyle(fontSize: 10.5, color: Palette.muted));
      case 'open':
        return InkWell(
          onTap: () => _copy(view.internetInvite),
          child: Text(
            'Other networks add this node with ${view.internetInvite ?? ''}',
            style: const TextStyle(fontSize: 10.5, color: Palette.accent),
          ),
        );
      default:
        return Text(status.detail ?? 'Not reachable from other networks.', style: const TextStyle(fontSize: 10.5, color: Palette.warn));
    }
  }

  Widget _relayBox(NodeApi api, PeerOverview view) {
    final status = view.relay;
    if (status.state == 'off') {
      return Row(
        children: [
          Expanded(
            child: TextField(
              controller: _relay,
              style: const TextStyle(fontFamily: 'Menlo', fontSize: 11.5),
              decoration: const InputDecoration(hintText: 'relay.example.com:7073'),
            ),
          ),
          const SizedBox(width: 8),
          AppButton(
            'Use relay',
            onPressed: _busy || _relay.text.trim().isEmpty ? null : () => _run(() async => api.setRelay(_relay.text.trim())),
          ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Relay ${status.address ?? ''} · ${status.state}',
                style: TextStyle(
                  fontSize: 11,
                  color: status.state == 'connected' ? Palette.good : Palette.warn,
                ),
              ),
              if (view.relayInvite != null)
                InkWell(
                  onTap: () => _copy(view.relayInvite),
                  child: Text(view.relayInvite!, style: const TextStyle(fontSize: 10.5, color: Palette.accent)),
                ),
              if (status.detail != null && status.state == 'retrying')
                Text(status.detail!, style: const TextStyle(fontSize: 10.5, color: Palette.warn)),
            ],
          ),
        ),
        AppButton('Stop', onPressed: _busy ? null : () => _run(() async => api.setRelay(null))),
      ],
    );
  }

  void _addPeer(NodeApi api) {
    final text = _address.text.trim();
    if (text.isEmpty) return;
    _run(() async {
      await api.addPeer(text);
      _address.clear();
    });
  }

  Widget _peerRow(NodeApi api, PeerInfo peer) {
    final (label, color) = switch (peer.status) {
      'online' => ('online', Palette.good),
      'waitingForApproval' => ('waiting for their approval', Palette.warn),
      'unreachable' => ('unreachable', Palette.bad),
      'pending' => ('wants to rent from you', Palette.accent),
      'inbound' => ('can rent from you', Palette.text),
      _ => (peer.status, Palette.muted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Palette.border))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(peer.id, style: const TextStyle(fontFamily: 'Menlo', fontSize: 11.5)),
                Text(
                  [
                    label,
                    if (peer.address != null) peer.address!,
                    if (peer.status == 'online') '${peer.offers.length} offer${peer.offers.length == 1 ? '' : 's'}',
                  ].join(' · '),
                  style: TextStyle(fontSize: 10.5, color: color),
                ),
                if (peer.flows.paid > 0 || peer.flows.earned > 0)
                  Text(
                    [
                      if (peer.flows.paid > 0) 'you paid ${credits(peer.flows.paid)} cr',
                      if (peer.flows.earned > 0) 'earned ${credits(peer.flows.earned)} cr',
                    ].join(' · '),
                    style: const TextStyle(fontSize: 10, color: Palette.faint),
                  ),
                if (peer.error != null && peer.status == 'unreachable')
                  Text(peer.error!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: Palette.bad)),
              ],
            ),
          ),
          if (widget.controls)
            AppButton('Remove', compact: true, onPressed: _busy ? null : () => _run(() async => api.removePeer(peer.id))),
        ],
      ),
    );
  }
}
