import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:peervps/core/api.dart';
import 'package:peervps/core/models.dart';
import 'package:peervps/core/pair.dart';

const _settings = ConnectionSettings(baseUrl: 'http://127.0.0.1:7070', token: 'pvps_test');

ApiClient _client(MockClient handler) => ApiClient(_settings, client: handler);

http.Response _json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

void main() {
  test('health is a plain GET with the bearer token', () async {
    late http.Request seen;
    final api = _client(MockClient((request) async {
      seen = request;
      return _json({'status': 'ok', 'nodeId': 'n', 'hypervisor': 'qemu', 'version': '1'});
    }));
    final health = await api.health();
    expect(health.nodeId, 'n');
    expect(seen.method, 'GET');
    expect(seen.url.path, '/v1/health');
    expect(seen.headers['authorization'], 'Bearer pvps_test');
  });

  test('offer filters become query parameters', () async {
    late http.Request seen;
    final api = _client(MockClient((request) async {
      seen = request;
      return _json([]);
    }));
    await api.offers(
      minVramMib: 8192,
      maxPricePerHour: 100000000,
      minVcpus: 2,
      minMemMib: 4096,
      accelerator: 'gpu',
    );
    expect(seen.url.queryParameters['sort'], 'price');
    expect(seen.url.queryParameters['minVramMib'], '8192');
    expect(seen.url.queryParameters['maxPricePerHour'], '100000000');
    expect(seen.url.queryParameters['minVcpus'], '2');
    expect(seen.url.queryParameters['minMemMib'], '4096');
    expect(seen.url.queryParameters['accelerator'], 'gpu');
  });

  test('the default accelerator is not sent as a filter', () async {
    late http.Request seen;
    final api = _client(MockClient((request) async {
      seen = request;
      return _json([]);
    }));
    await api.offers(accelerator: 'none', minVramMib: 0);
    expect(seen.url.queryParameters.containsKey('accelerator'), isFalse);
    expect(seen.url.queryParameters.containsKey('minVramMib'), isFalse);
  });

  test('API errors keep their machine-readable code', () async {
    final api = _client(MockClient((request) async => _json({
          'error': {'code': 'insufficient_funds', 'message': 'not enough credits'},
        }, 402)));
    await expectLater(
      api.account(),
      throwsA(isA<ApiException>()
          .having((e) => e.code, 'code', 'insufficient_funds')
          .having((e) => e.message, 'message', 'not enough credits')
          .having((e) => e.status, 'status', 402)),
    );
  });

  test('a non-JSON failure becomes an internal error', () async {
    final api = _client(MockClient((request) async => http.Response('gateway down', 502)));
    await expectLater(api.account(), throwsA(isA<ApiException>().having((e) => e.code, 'code', 'internal')));
  });

  test('deploy posts the offer and the full spec', () async {
    late http.Request seen;
    final api = _client(MockClient((request) async {
      seen = request;
      return _json({
        'id': 'inst-1',
        'vm': 'vm-1',
        'renter': 'demo-agent',
        'offerId': 'this-machine',
        'spec': {'vcpus': 2, 'memMib': 2048, 'diskGib': 20, 'image': 'debian-13'},
        'state': 'running',
        'virtualIp': '10.147.0.2',
        'pricePerSec': 300,
        'createdAt': 1,
      }, 201);
    }));
    final deployed = await api.deploy(
      'this-machine',
      const VmSpec(vcpus: 2, memMib: 2048, diskGib: 20, image: 'debian-13', confidential: false),
    );
    expect(deployed.id, 'inst-1');
    final body = jsonDecode(seen.body) as Map<String, dynamic>;
    expect(body['offerId'], 'this-machine');
    expect((body['spec'] as Map<String, dynamic>)['image'], 'debian-13');
  });

  test('console is null when the backend has none', () async {
    final api = _client(MockClient((request) async => _json({'console': null})));
    expect(await api.console('inst-1'), isNull);
  });

  test('top-ups post microcredits', () async {
    late http.Request seen;
    final api = _client(MockClient((request) async {
      seen = request;
      return _json({
        'credited': {'balance': 5000000},
      });
    }));
    final outcome = await api.topUp(5000000);
    expect(outcome.balance, 5000000);
    expect(jsonDecode(seen.body)['amount'], 5000000);
  });

  test('access unwraps the optional guest endpoint', () async {
    final api = _client(MockClient((request) async => _json({'access': null})));
    expect(await api.access('inst-1'), isNull);
  });

  test('the event stream decodes SSE frames', () async {
    final client = MockClient.streaming((request, bodyStream) async {
      final controller = StreamController<List<int>>();
      scheduleMicrotask(() {
        controller.add(utf8.encode('event: metrics\ndata: {"type":"metrics","cpuLoadPct":5,"netRxBps":1,"netTxBps":2}\n\n'));
        controller.add(utf8.encode(': keep-alive\n\n'));
        controller.add(utf8.encode('event: balance\ndata: {"type":"balance","account":"a","balance":9}\n\n'));
        controller.close();
      });
      return http.StreamedResponse(controller.stream, 200);
    });
    final api = ApiClient(_settings, client: client);
    final frames = await api.events().toList();
    expect(frames, hasLength(2));
    expect(frames.first['type'], 'metrics');
    expect(frames.last['balance'], 9);
  });

  test('an event stream refusal surfaces as an ApiException', () async {
    final client = MockClient.streaming((request, bodyStream) async =>
        http.StreamedResponse(const Stream.empty(), 401));
    final api = ApiClient(_settings, client: client);
    await expectLater(api.events().toList(), throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)));
  });
}
