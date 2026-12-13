import 'package:flutter_test/flutter_test.dart';
import 'package:peervps/core/pair.dart';

void main() {
  test('pairing link carries base URL, token and pin', () {
    final settings = ConnectionSettings.parse(
      'peervps://192.168.1.20:7070?token=pvps_abc&pin=sha256:AbC123',
    );
    expect(settings.baseUrl, 'https://192.168.1.20:7070');
    expect(settings.token, 'pvps_abc');
    expect(settings.pin, 'sha256:abc123');
    expect(settings.pinned, isTrue);
    expect(settings.secure, isTrue);
  });

  test('a loopback pairing link without pin stays plain HTTP', () {
    final settings = ConnectionSettings.parse('peervps://127.0.0.1?token=pvps_abc');
    expect(settings.baseUrl, 'http://127.0.0.1:7070');
    expect(settings.pin, isNull);
  });

  test('https URLs are accepted with a token in the query', () {
    final settings = ConnectionSettings.parse('https://node.example.com:7443/?token=pvps_x&pin=sha256:aa');
    expect(settings.baseUrl, 'https://node.example.com:7443');
    expect(settings.token, 'pvps_x');
    expect(settings.pin, 'sha256:aa');
  });

  test('fingerprints normalize from bare hex', () {
    expect(ConnectionSettings.normalizePin('AABBCC'), 'sha256:aabbcc');
    expect(ConnectionSettings.normalizePin('sha256:AABB'), 'sha256:aabb');
  });

  test('pairing link round trips', () {
    const settings = ConnectionSettings(
      baseUrl: 'https://10.0.0.5:7070',
      token: 'pvps_t',
      pin: 'sha256:abc',
    );
    final parsed = ConnectionSettings.parse(settings.toPairingLink());
    expect(parsed.baseUrl, settings.baseUrl);
    expect(parsed.token, settings.token);
    expect(parsed.pin, settings.pin);
  });

  test('JSON round trip keeps the pin optional', () {
    const withPin = ConnectionSettings(baseUrl: 'https://h:1', token: 't', pin: 'sha256:aa');
    final restored = ConnectionSettings.fromJson(
      Map<String, dynamic>.from(withPin.toJson()),
    )!;
    expect(restored.pin, 'sha256:aa');
    const without = ConnectionSettings(baseUrl: 'http://h:2', token: 't');
    expect(ConnectionSettings.fromJson(Map<String, dynamic>.from(without.toJson()))!.pin, isNull);
  });

  test('a relayed link carries the node id as a path segment', () {
    final settings = ConnectionSettings.parse(
      'peervps://relay.example.com:7073/pv-1a2b3c4d5e6f7a8b?token=pvps_abc&pin=sha256:AbC123',
    );
    expect(settings.baseUrl, 'https://relay.example.com:7073');
    expect(settings.relayNode, 'pv-1a2b3c4d5e6f7a8b');
    expect(settings.relayed, isTrue);
    expect(settings.pin, 'sha256:abc123');
    // The same link comes back out of the settings.
    expect(ConnectionSettings.parse(settings.toPairingLink()).relayNode, settings.relayNode);
  });

  test('a relayed link needs the node fingerprint', () {
    expect(
      () => ConnectionSettings.parse('peervps://relay.example.com:7073/pv-1a2b?token=pvps_abc'),
      throwsFormatException,
    );
  });

  test('JSON round trip keeps the relay node', () {
    const relayed = ConnectionSettings(
      baseUrl: 'https://relay.example.com:7073',
      token: 't',
      pin: 'sha256:aa',
      relayNode: 'pv-1a2b',
    );
    final restored = ConnectionSettings.fromJson(Map<String, dynamic>.from(relayed.toJson()))!;
    expect(restored.relayNode, 'pv-1a2b');
    expect(restored.relayed, isTrue);
    expect(restored.toPairingLink(), relayed.toPairingLink());
  });

  test('bad input is rejected', () {
    expect(() => ConnectionSettings.parse('ftp://host'), throwsFormatException);
    expect(() => ConnectionSettings.parse('peervps://host:7070'), throwsFormatException);
    expect(() => ConnectionSettings.parse(''), throwsFormatException);
  });

  test('endpoints keep the origin and add paths/queries', () {
    const settings = ConnectionSettings(baseUrl: 'http://127.0.0.1:7070', token: 't');
    expect(settings.endpoint('/v1/account').toString(), 'http://127.0.0.1:7070/v1/account');
    expect(settings.endpoint('/v1/offers', {'sort': 'price'}).toString(),
        'http://127.0.0.1:7070/v1/offers?sort=price');
  });
}
