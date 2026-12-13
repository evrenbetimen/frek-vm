/// HTTP client for the PeerVPS node API (`/v1`).
///
/// The node is the source of truth; this client only speaks its JSON contract.
/// HTTPS nodes pair with a self-signed certificate, so the client pins the
/// SHA-256 fingerprint from the pairing link instead of trusting a CA.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'models.dart';
import 'pair.dart';

class ApiException implements Exception {
  final String code;
  final String message;
  final int? status;

  const ApiException(this.code, this.message, [this.status]);

  @override
  String toString() => '$code: $message';
}

/// Everything a view can ask a node. Kept as an interface so tests (and the
/// widget tests) can supply a node without a network.
abstract class NodeApi {
  Future<Health> health();
  Future<HostSnapshot> host();
  Future<HostAllocation> setAllocation(HostAllocation allocation);
  Future<List<Offer>> offers({
    int? minVramMib,
    int? maxPricePerHour,
    double? minSlaPct,
    String? accelerator,
    int? minVcpus,
    int? minMemMib,
    String sort = 'price',
    int? limit,
  });
  Future<Instance> deploy(String offerId, VmSpec spec);
  Future<List<Instance>> instances();
  Future<Instance> scale(String id, int replicas);
  Future<Instance> terminate(String id);
  Future<AccountSummary> account();
  Future<WebhookOutcome> topUp(int amount);
  Future<GuestAccess?> access(String id);
  Future<String?> console(String id);
  Future<void> sendConsole(String id, String data);
  Future<Images> images();
  Future<void> pullImage(String name);
  Future<String> importImage(String path);
  Future<Topology> topology();
  Future<Topology> killPeer(String peer);
  Future<Topology> restorePeer(String peer);
  Future<PeerOverview> peers();
  Future<PeerInfo> addPeer(String address);
  Future<PeerInfo> approvePeer(String id);
  Future<void> removePeer(String id);
  Future<InternetStatus> setInternet(bool enabled);
  Future<RelayStatus> setRelay(String? address);

  /// Node events as decoded JSON frames; the stream ends when the connection
  /// drops and callers reconnect.
  Stream<Map<String, dynamic>> events();
}

class ApiClient implements NodeApi {
  final ConnectionSettings settings;
  final http.Client _client;

  /// How long a normal request may take before it is reported as unreachable.
  static const Duration timeout = Duration(seconds: 20);

  /// Lifecycle calls wait on the node (a snapshot migration alone is allowed
  /// ten minutes), so they need a deadline of their own.
  static const Duration lifecycleTimeout = Duration(minutes: 11);

  ApiClient._(this.settings, this._client);

  factory ApiClient(ConnectionSettings settings, {http.Client? client}) {
    return ApiClient._(settings, client ?? _pinnedClient(settings));
  }

  /// A client that trusts exactly one certificate when the pairing link pins a
  /// fingerprint. The default roots are dropped for that client: with them, a
  /// publicly trusted certificate for the same host would pass normal
  /// validation, never reach [HttpClient.badCertificateCallback], and receive
  /// the bearer token — the pin would be moot.
  static http.Client _pinnedClient(ConnectionSettings settings) {
    final pin = settings.pin;
    final pinned = pin != null && pin.isNotEmpty;
    final inner = HttpClient(
      context: pinned ? SecurityContext(withTrustedRoots: false) : SecurityContext.defaultContext,
    )..connectionTimeout = timeout;
    if (pinned) {
      final expected = pin.toLowerCase();
      inner.badCertificateCallback = (cert, host, port) =>
          'sha256:${sha256.convert(cert.der).toString()}' == expected;
    }
    if (settings.relayed) {
      inner.connectionFactory = (uri, proxyHost, proxyPort) => _relayTask(settings);
    }
    return IOClient(inner);
  }

  /// Open a connection through the relay: say which node we want in one plain
  /// line, then run TLS inside the spliced stream so the relay only ever sees
  /// ciphertext and the pin still decides the node's identity.
  ///
  /// The relay answers nothing when it can route us (a refusal is a plaintext
  /// line followed by a close), so the handshake that follows is also the
  /// proof that the node was reached: the routing line must not be followed by
  /// any read here, or TLS would start on a socket we already drained.
  static Future<ConnectionTask<Socket>> _relayTask(ConnectionSettings settings) async {
    final origin = settings.origin;
    final host = origin.host;
    final port = origin.hasPort ? origin.port : (settings.secure ? 443 : 80);
    final socket = await Socket.connect(host, port, timeout: timeout);
    try {
      socket.write('dashboard ${settings.relayNode}\n');
      await socket.flush();
      final pin = settings.pin!.toLowerCase();
      // `HttpClient.connectionTimeout` only wraps the socket a factory hands
      // back, not the wait inside it, so the handshake gets its own deadline —
      // otherwise a relay that stops forwarding mid-TLS stalls SSE reconnect
      // for good.
      final secure = await SecureSocket.secure(
        socket,
        host: host,
        context: SecurityContext(withTrustedRoots: false),
        onBadCertificate: (cert) => 'sha256:${sha256.convert(cert.der).toString()}' == pin,
      ).timeout(timeout);
      return ConnectionTask.fromSocket(Future.value(secure), socket.destroy);
    } on TimeoutException {
      socket.destroy();
      throw const SocketException('the relay did not finish the TLS handshake in time');
    } on HandshakeException {
      socket.destroy();
      throw SocketException(
        'the relay could not reach ${settings.relayNode}: it may be offline, '
        'or the link may be stale',
      );
    } catch (_) {
      socket.destroy();
      rethrow;
    }
  }

  Map<String, String> get _headers => {
        'authorization': 'Bearer ${settings.token}',
        'accept': 'application/json',
      };

  Uri _uri(String path, [Map<String, String>? query]) => settings.endpoint(path, query);

  Future<Object?> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    Duration deadline = timeout,
  }) async {
    final request = http.Request(method, _uri(path, query))..headers.addAll(_headers);
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    http.Response response;
    try {
      final streamed = await _client.send(request).timeout(deadline);
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw const ApiException('timeout', 'the node did not answer in time');
    } on SocketException catch (e) {
      throw ApiException('unreachable', e.message);
    } on HttpException catch (e) {
      throw ApiException('unreachable', e.message);
    }
    return _decode(response);
  }

  Object? _decode(http.Response response) {
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    Object? json;
    if (text.isNotEmpty) {
      try {
        json = jsonDecode(text);
      } on FormatException {
        json = null;
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (json is Map<String, dynamic> && json['error'] is Map<String, dynamic>) {
        final error = json['error'] as Map<String, dynamic>;
        throw ApiException(
          error['code'] as String? ?? 'internal',
          error['message'] as String? ?? 'request failed',
          response.statusCode,
        );
      }
      throw ApiException('internal', 'HTTP ${response.statusCode}', response.statusCode);
    }
    return json;
  }

  Map<String, dynamic> _map(Object? json) => json is Map<String, dynamic> ? json : const {};

  List<Map<String, dynamic>> _list(Object? json) =>
      json is List ? json.whereType<Map<String, dynamic>>().toList(growable: false) : const [];

  @override
  Future<Health> health() async => Health.fromJson(_map(await _send('GET', '/v1/health')));

  @override
  Future<HostSnapshot> host() async => HostSnapshot.fromJson(_map(await _send('GET', '/v1/host')));

  @override
  Future<HostAllocation> setAllocation(HostAllocation allocation) async =>
      HostAllocation.fromJson(_map(await _send('PUT', '/v1/host/allocation', body: allocation.toJson())));

  @override
  Future<List<Offer>> offers({
    int? minVramMib,
    int? maxPricePerHour,
    double? minSlaPct,
    String? accelerator,
    int? minVcpus,
    int? minMemMib,
    String sort = 'price',
    int? limit,
  }) async {
    final query = <String, String>{
      'sort': sort,
      if (minVramMib != null && minVramMib > 0) 'minVramMib': '$minVramMib',
      if (maxPricePerHour != null) 'maxPricePerHour': '$maxPricePerHour',
      if (minSlaPct != null) 'minSlaPct': '$minSlaPct',
      if (accelerator != null && accelerator != 'none') 'accelerator': accelerator,
      if (minVcpus != null) 'minVcpus': '$minVcpus',
      if (minMemMib != null) 'minMemMib': '$minMemMib',
      if (limit != null) 'limit': '$limit',
    };
    final json = await _send('GET', '/v1/offers', query: query);
    return _list(json).map(Offer.fromJson).toList(growable: false);
  }

  @override
  Future<Instance> deploy(String offerId, VmSpec spec) async => Instance.fromJson(_map(await _send(
        'POST',
        '/v1/instances',
        body: {'offerId': offerId, 'spec': spec.toJson()},
        deadline: lifecycleTimeout,
      )));

  @override
  Future<List<Instance>> instances() async =>
      _list(await _send('GET', '/v1/instances')).map(Instance.fromJson).toList(growable: false);

  @override
  Future<Instance> scale(String id, int replicas) async => Instance.fromJson(_map(await _send(
        'POST',
        '/v1/instances/$id/scale',
        body: {'replicas': replicas},
        deadline: lifecycleTimeout,
      )));

  @override
  Future<Instance> terminate(String id) async =>
      Instance.fromJson(_map(await _send('DELETE', '/v1/instances/$id', deadline: lifecycleTimeout)));

  @override
  Future<AccountSummary> account() async => AccountSummary.fromJson(_map(await _send('GET', '/v1/account')));

  @override
  Future<WebhookOutcome> topUp(int amount) async =>
      WebhookOutcome.fromJson(await _send('POST', '/v1/account/top-up', body: {'amount': amount}));

  @override
  Future<GuestAccess?> access(String id) async {
    final access = _map(await _send('GET', '/v1/instances/$id/access'))['access'];
    return access is Map<String, dynamic> ? GuestAccess.fromJson(access) : null;
  }

  @override
  Future<String?> console(String id) async =>
      _map(await _send('GET', '/v1/instances/$id/console'))['console'] as String?;

  @override
  Future<void> sendConsole(String id, String data) async {
    await _send('POST', '/v1/instances/$id/console', body: {'input': data});
  }

  @override
  Future<Images> images() async => Images.fromJson(_map(await _send('GET', '/v1/images')));

  @override
  Future<void> pullImage(String name) async {
    await _send('POST', '/v1/images/${Uri.encodeComponent(name)}/pull');
  }

  @override
  Future<String> importImage(String path) async {
    final json = _map(await _send(
      'POST',
      '/v1/images/import',
      body: {'path': path},
      deadline: lifecycleTimeout,
    ));
    return json['importing'] as String? ?? '';
  }

  @override
  Future<Topology> topology() async => Topology.fromJson(_map(await _send('GET', '/v1/failover')));

  @override
  Future<Topology> killPeer(String peer) async =>
      Topology.fromJson(_map(await _send('POST', '/v1/failover/peers/$peer/kill')));

  @override
  Future<Topology> restorePeer(String peer) async =>
      Topology.fromJson(_map(await _send('POST', '/v1/failover/peers/$peer/restore')));

  @override
  Future<PeerOverview> peers() async => PeerOverview.fromJson(_map(await _send('GET', '/v1/peers')));

  @override
  Future<PeerInfo> addPeer(String address) async =>
      PeerInfo.fromJson(_map(await _send('POST', '/v1/peers', body: {'address': address})));

  @override
  Future<PeerInfo> approvePeer(String id) async =>
      PeerInfo.fromJson(_map(await _send('POST', '/v1/peers/$id/approve')));

  @override
  Future<void> removePeer(String id) async {
    await _send('DELETE', '/v1/peers/$id');
  }

  @override
  Future<InternetStatus> setInternet(bool enabled) async =>
      InternetStatus.fromJson(_map(await _send('PUT', '/v1/peers/internet', body: {'enabled': enabled})));

  @override
  Future<RelayStatus> setRelay(String? address) async =>
      RelayStatus.fromJson(_map(await _send('PUT', '/v1/peers/relay', body: {'address': address})));

  @override
  Stream<Map<String, dynamic>> events() async* {
    final request = http.Request('GET', _uri('/v1/events'))
      ..headers.addAll({
        ..._headers,
        'accept': 'text/event-stream',
        'cache-control': 'no-cache',
      });
    final response = await _client.send(request);
    if (response.statusCode != 200) {
      throw ApiException('events', 'event stream refused (HTTP ${response.statusCode})', response.statusCode);
    }
    var data = StringBuffer();
    await for (final line
        in response.stream.transform(utf8.decoder).transform(const LineSplitter())) {
      if (line.isEmpty) {
        if (data.isNotEmpty) {
          final text = data.toString();
          data = StringBuffer();
          try {
            final json = jsonDecode(text);
            if (json is Map<String, dynamic>) yield json;
          } on FormatException {
            // A malformed frame is skipped; the stream keeps going.
          }
        }
        continue;
      }
      if (line.startsWith('data:')) {
        data.write(line.substring(5).trimLeft());
      }
      // `event:` and `:` heartbeat lines carry nothing the reducer needs.
    }
  }
}
