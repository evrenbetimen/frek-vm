import 'package:flutter_test/flutter_test.dart';
import 'package:peervps/core/live.dart';
import 'package:peervps/core/models.dart';

import 'support/fake_api.dart';

LiveController _controller() => LiveController(FakeApi(), autoStart: false);

Map<String, dynamic> _metrics(double cpu) => {
      'type': 'metrics',
      'cpuLoadPct': cpu,
      'cpuTempC': 40,
      'memUsedMib': 1024,
      'memTotalMib': 8192,
      'runningVms': 1,
      'slaPct': 100,
      'netRxBps': 100,
      'netTxBps': 50,
    };

void main() {
  test('metrics update the latest sample and a capped history', () {
    final live = _controller();
    for (var i = 0; i < 300; i++) {
      live.applyFrame(_metrics(i.toDouble()));
    }
    expect(live.metrics?.cpuLoadPct, 299);
    expect(live.cpuHistory.length, LiveController.historyLimit);
    expect(live.cpuHistory.last, 299);
    expect(live.netHistory.last, 150);
    live.dispose();
  });

  test('balances are merged per account', () {
    final live = _controller();
    live.applyFrame({'type': 'balance', 'account': 'demo-agent', 'balance': 1000});
    live.applyFrame({'type': 'balance', 'account': 'someone', 'balance': 5});
    live.applyFrame({'type': 'balance', 'account': 'demo-agent', 'balance': 2000});
    expect(live.balances['demo-agent'], 2000);
    expect(live.balances['someone'], 5);
    live.dispose();
  });

  test('failover transitions keep the newest sixty', () {
    final live = _controller();
    for (var i = 0; i < 70; i++) {
      live.applyFrame({
        'type': 'failover',
        'peer': 'host-b',
        'phase': i.isEven ? 'suspect' : 'healthy',
        'missedHeartbeats': i,
        'movedVips': <String>[],
        'atMs': i,
      });
    }
    expect(live.failovers.length, LiveController.logLimit);
    expect(live.failovers.last.missedHeartbeats, 69);
    live.dispose();
  });

  test('route changes update the overlay map and the log', () {
    final live = _controller();
    live.applyFrame({'type': 'routeChanged', 'virtualIp': '10.147.0.200', 'peer': 'host-c', 'endpoint': '1.2.3.4:5'});
    expect(live.routes['10.147.0.200']?.peer, 'host-c');
    expect(live.log.single, isA<RouteEvent>());
    live.dispose();
  });

  test('unknown events are kept for the log without breaking dispatch', () {
    final live = _controller();
    live.applyFrame({'type': 'slashed', 'provider': 'p', 'renter': 'r', 'amount': 5, 'reason': 'sla'});
    expect(live.log.single, isA<OtherEvent>());
    expect(live.metrics, isNull);
    live.dispose();
  });
}
