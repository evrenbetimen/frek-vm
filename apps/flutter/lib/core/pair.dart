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
library;

import 'dart:convert';

class ConnectionSettings {
  /// Origin only, no trailing slash, e.g. `https://192.168.1.20:7070`.
  final String baseUrl;
  final String token;

  /// `sha256:<hex>`, or `null` for a node behind a trusted certificate.
  final String? pin;

  const ConnectionSettings({required this.baseUrl, required this.token, this.pin});

  bool get pinned => pin != null && pin!.isNotEmpty;
  bool get secure => baseUrl.startsWith('https://');

  Uri get origin => Uri.parse(baseUrl);

  Uri endpoint(String path, [Map<String, String>? query]) {
    final base = origin;
    return base.replace(
      path: path,
      queryParameters: query == null || query.isEmpty ? null : query,
    );
  }

  ConnectionSettings copyWith({String? baseUrl, String? token, String? pin, bool clearPin = false}) =>
      ConnectionSettings(
        baseUrl: baseUrl ?? this.baseUrl,
        token: token ?? this.token,
        pin: clearPin ? null : (pin ?? this.pin),
      );

  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'token': token,
        if (pin != null) 'pin': pin,
      };

  static ConnectionSettings? fromJson(Map<String, dynamic> json) {
    final baseUrl = json['baseUrl'];
    final token = json['token'];
    if (baseUrl is! String || token is! String) return null;
    final pin = json['pin'];
    return ConnectionSettings(baseUrl: normalizeBaseUrl(baseUrl), token: token, pin: pin is String ? pin : null);
  }

  String toPairingLink() {
    final query = <String, String>{'token': token};
    if (pinned) query['pin'] = pin!;
    return Uri.parse(baseUrl).replace(scheme: 'peervps', queryParameters: query).toString();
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
        return ConnectionSettings(
          baseUrl: '${secure ? 'https' : 'http'}://${uri.host}:$port',
          token: token,
          pin: pin,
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
