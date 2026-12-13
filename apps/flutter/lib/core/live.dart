/// Live node state fed by the `/v1/events` SSE stream.
///
/// The stream can drop (a phone switching networks, a laptop sleeping). The
/// controller reconnects with a capped exponential backoff and keeps the last
/// metrics and every discrete event, so views stay useful while it retries.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'api.dart';
import 'format.dart' show tail;
import 'models.dart';

class RouteState {
  final String peer;
  final String endpoint;

  const RouteState(this.peer, this.endpoint);
}

class LiveController extends ChangeNotifier {
  final NodeApi api;

  /// Run-loop history: 240 × 250 ms = one minute of telemetry.
  static const int historyLimit = 240;
  static const int logLimit = 60;

  HostMetrics? metrics;
  final List<double> cpuHistory = [];
  final List<double> netHistory = [];
  final Map<String, Micros> balances = {};
  final List<FailoverTransition> failovers = [];
  final Map<String, RouteState> routes = {};
  final List<LiveEvent> log = [];
  bool connected = false;
  String? lastError;
  DateTime? lastEventAt;

  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _retry;
  int _attempt = 0;
  bool _disposed = false;
  bool _autoStart;

  LiveController(this.api, {bool autoStart = true}) : _autoStart = autoStart;

  void start() {
    if (!_autoStart) _autoStart = true;
    _connect();
  }

  void _connect() {
    if (_disposed) return;
    _sub?.cancel();
    _sub = api.events().listen(
      (frame) {
        _attempt = 0;
        connected = true;
        lastEventAt = DateTime.now();
        lastError = null;
        applyFrame(frame);
        notifyListeners();
      },
      onError: (Object error) {
        _retryLater(error);
      },
      onDone: () {
        _retryLater(null);
      },
      cancelOnError: true,
    );
  }

  void _retryLater(Object? error) {
    if (_disposed) return;
    connected = false;
    lastError = error is ApiException ? error.toString() : 'event stream disconnected';
    notifyListeners();
    _sub?.cancel();
    _sub = null;
    final delay = Duration(seconds: _attempt >= 4 ? 10 : 1 << _attempt);
    _attempt = _attempt > 4 ? _attempt : _attempt + 1;
    _retry?.cancel();
    _retry = Timer(delay, _connect);
  }

  /// Apply one decoded event. Exposed for tests.
  void applyFrame(Map<String, dynamic> frame) {
    final event = parseLiveEvent(frame);
    if (event == null) return;
    switch (event) {
      case MetricsEvent(:final metrics):
        this.metrics = metrics;
        _push(cpuHistory, metrics.cpuLoadPct, historyLimit);
        _push(netHistory, metrics.netBps.toDouble(), historyLimit);
      case BalanceEvent(:final account, :final balance):
        balances[account] = balance;
      case FailoverEvent(:final transition):
        _push(failovers, transition, logLimit);
      case RouteEvent(:final virtualIp, :final peer, :final endpoint):
        routes[virtualIp] = RouteState(peer, endpoint);
        _push(log, event, logLimit);
      case VmStateEvent() || OtherEvent():
        _push(log, event, logLimit);
    }
  }

  void _push<T>(List<T> target, T value, int limit) {
    target.add(value);
    if (target.length > limit) {
      final next = tail(target, limit);
      target
        ..clear()
        ..addAll(next);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _retry?.cancel();
    _sub?.cancel();
    super.dispose();
  }
}
