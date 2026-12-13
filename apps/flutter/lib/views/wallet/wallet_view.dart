import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../widgets/ui.dart';

const _labels = {
  'top_up': 'Top-up',
  'usage': 'Compute usage',
  'platform_fee': 'Platform fee',
  'slash_compensation': 'SLA compensation',
  'collateral_lock': 'Collateral locked',
  'collateral_unlock': 'Collateral released',
  'pool_stake': 'Pool stake',
};

class WalletView extends StatefulWidget {
  const WalletView({super.key});

  @override
  State<WalletView> createState() => _WalletViewState();
}

class _WalletViewState extends State<WalletView> {
  AccountSummary? _summary;
  String? _error;
  bool _busy = false;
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
      final summary = await AppScope.read(context).api.account();
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _topUp(int creditAmount) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.read(context).api.topUp(creditAmount * microsPerCredit);
      await _refresh();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    if (summary == null) {
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            EmptyHint(_error ?? 'Loading wallet…'),
            ErrorNote(_error),
          ],
        ),
      );
    }
    return LiveBuilder(
      builder: (context, live) {
        final balance = live.balances[summary.account] ?? summary.balance;
        final burn = summary.history.where((h) => h.kind == 'usage').take(20).toList();
        final burned = burn.fold<int>(0, (sum, h) => sum + h.delta);
        return SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: 260,
                    child: StatTile(
                      label: 'Available credits',
                      value: '${credits(balance)} cr',
                      hint: summary.account,
                    ),
                  ),
                  SizedBox(
                    width: 260,
                    child: StatTile(
                      label: 'Recent usage',
                      value: '${credits(-burned)} cr',
                      hint: 'last ${burn.length} settlements',
                    ),
                  ),
                  SizedBox(
                    width: 260,
                    child: Panel(
                      title: 'Top up',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final amount in [5, 25, 100])
                                AppButton(
                                  '+$amount cr',
                                  onPressed: _busy ? null : () => _topUp(amount),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          const Muted('Simulated gateway; runs through the signed-webhook verifier.'),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ErrorNote(_error),
              Panel(
                title: 'Billing log',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TableRowLayout(
                      padding: const EdgeInsets.only(bottom: 6),
                      cells: [
                        headerCell('Time'),
                        headerCell('Entry', flex: 2),
                        headerCell('Reference', flex: 2),
                        headerCell('Amount', align: TextAlign.right),
                        headerCell('Balance', align: TextAlign.right),
                      ],
                    ),
                    for (final entry in summary.history)
                      Container(
                        decoration: const BoxDecoration(border: Border(top: BorderSide(color: Palette.border))),
                        child: TableRowLayout(
                          cells: [
                            cell(clock(entry.at), color: Palette.muted, mono: true),
                            cell(_labels[entry.kind] ?? entry.kind, flex: 2),
                            cell(entry.reference ?? '—', flex: 2, color: Palette.faint, mono: true),
                            cell(
                              '${entry.delta >= 0 ? '+' : ''}${credits(entry.delta, 4)}',
                              align: TextAlign.right,
                              color: entry.delta >= 0 ? Palette.good : Palette.bad,
                              mono: true,
                            ),
                            cell(credits(entry.balanceAfter), align: TextAlign.right, mono: true),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
