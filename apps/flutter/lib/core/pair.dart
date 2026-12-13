/// Where a PeerVPS client connects, and the pairing link that carries it.
///
/// A pairing link looks like:
///
/// ```text
/// peervps://192.168.1.20:7070?token=pvps_…&pin=sha256:…
/// ```
///
/// `pin` is the SHA-256 fingerprint of the node's self-signed certificate.
/// A client that has it accepts exactly that certificate and nothing else.
///
/// A node that cannot accept connections (CGNAT) is reached through a relay,
/// which shows up as a path segment after the relay's own address:
///
/// ```text
/// peervps://relay.example.com:7073/pv-1a2b3c4d5e6f7a8b?token=pvps_…&pin=sha256:…
/// ```
///
/// The relay only splices bytes: the TLS session still runs to the node and the
/// `pin` still decides whether that node is the right one.
library;

import 'dart:convert';

class ConnectionSettings {
  /// Origin only, no trailing slash, e.g. `https://192.168.1.20:7070`.
  final String baseUrl;
  final String token;

  /// `sha256:<hex>`, or `null` for a node behind a trusted certificate.
  final String? pin;

  /// The node id to ask a relay for, when [baseUrl] is a relay rather than the
  /// node itself. Connections then tunnel `dashboard <id>` through the relay.
  final String? relayNode;

  const ConnectionSettings({required this.baseUrl, required this.token, this.pin, this.relayNode});

  bool get pinned => pin != null && pin!.isNotEmpty;
  bool get secure => baseUrl.startsWith('https://');
  bool get relayed => relayNode != null && relayNode!.isNotEmpty;

  Uri get origin => Uri.parse(baseUrl);

  Uri endpoint(String path, [Map<String, String>? query]) {
    final base = origin;
    return base.replace(
      path: path,
      queryParameters: query == null || query.isEmpty ? null : query,
    );
  }

  ConnectionSettings copyWith({
    String? baseUrl,
    String? token,
    String? pin,
    bool clearPin = false,
    String? relayNode,
    bool clearRelay = false,
  }) =>
      ConnectionSettings(
        baseUrl: baseUrl ?? this.baseUrl,
        token: token ?? this.token,
        pin: clearPin ? null : (pin ?? this.pin),
        relayNode: clearRelay ? null : (relayNode ?? this.relayNode),
      );

  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'token': token,
        if (pin != null) 'pin': pin,
        if (relayed) 'relayNode': relayNode,
      };

  static ConnectionSettings? fromJson(Map<String, dynamic> json) {
    final baseUrl = json['baseUrl'];
    final token = json['token'];
    if (baseUrl is! String || token is! String) return null;
    final pin = json['pin'];
    final relayNode = json['relayNode'];
    return ConnectionSettings(
      baseUrl: normalizeBaseUrl(baseUrl),
      token: token,
      pin: pin is String ? pin : null,
      relayNode: relayNode is String && relayNode.isNotEmpty ? relayNode : null,
    );
  }

  String toPairingLink() {
    final query = <String, String>{'token': token};
    if (pinned) query['pin'] = pin!;
    final link = Uri.parse(baseUrl).replace(
      scheme: 'peervps',
      path: relayed ? '/$relayNode' : '',
      queryParameters: query,
    );
    return link.toString();
  }

  static ConnectionSettings parse(String raw) {
    final text = raw.trim();
    if (text.isEmpty) throw const FormatException('paste a pairing link or a server URL');
    final uri = Uri.parse(text);
    final query = uri.queryParameters;
    final token = (query['token'] ?? '').trim();
    final pinRaw = (query['pin'] ?? '').trim();
    final pin = pinRaw.isEmpty ? null : normalizePin(pinRaw);
    switch (uri.scheme) {
      case 'peervps':
        if (uri.host.isEmpty) throw const FormatException('the pairing link has no host');
        if (token.isEmpty) throw const FormatException('the pairing link has no token');
        final secure = pin != null;
        final port = uri.hasPort ? uri.port : 7070;
        // A path segment names a node at a relay; nothing else is valid there.
        final path = uri.pathSegments.where((s) => s.isNotEmpty).toList();
        if (path.length > 1) throw const FormatException('a pairing link names at most one node');
        final relayNode = path.isEmpty ? null : path.first;
        if (relayNode != null && !secure) {
          throw const FormatException('a relayed link needs the node fingerprint (pin)');
        }
        return ConnectionSettings(
          baseUrl: '${secure ? 'https' : 'http'}://${uri.host}:$port',
          token: token,
          pin: pin,
          relayNode: relayNode,
        );
      case 'http':
      case 'https':
        if (uri.host.isEmpty) throw const FormatException('the URL has no host');
        return ConnectionSettings(
          baseUrl: normalizeBaseUrl(text.split('?').first),
          token: token,
          pin: pin,
        );
      default:
        throw const FormatException('use a peervps:// pairing link or an http(s):// URL');
    }
  }

  static String normalizeBaseUrl(String url) {
    var value = url.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  static String normalizePin(String pin) {
    final lower = pin.trim().toLowerCase().replaceAll(':', '');
    // Accept both `sha256:<hex>` and a bare hex fingerprint.
    final hex = lower.startsWith('sha256') ? lower.substring(6) : lower;
    return 'sha256:$hex';
  }

  static String encodeJson(ConnectionSettings settings) => jsonEncode(settings.toJson());
}
