import 'package:flutter_test/flutter_test.dart';
import 'package:peervps/app/app_controller.dart';
import 'package:peervps/core/api.dart';
import 'package:peervps/core/caps.dart';
import 'package:peervps/core/models.dart';
import 'package:peervps/core/pair.dart';
import 'package:peervps/core/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_api.dart';

/// A node that answers the health probe but refuses the bearer token, which is
/// what a node restarted with a new per-run pairing key looks like.
class _StaleTokenApi extends FakeApi {
  @override
  Future<AccountSummary> account() async =>
      throw const ApiException('unauthorized', 'invalid api key', 401);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a refused token lands on pairing instead of the dashboard', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SettingsStore(prefs: () async => SharedPreferences.getInstance());
    final controller = AppController(
      caps: AppCapabilities.desktop,
      store: store,
      open: (_) => _StaleTokenApi(),
    );
    addTearDown(controller.dispose);

    final settings = ConnectionSettings(baseUrl: 'http://127.0.0.1:7070', token: 'pvps_stale');
    expect(await controller.connect(settings), isFalse);
    expect(controller.connected, isFalse);
    expect(controller.error, contains('pairing expired'));
    // The dead credential is not kept for the next launch.
    expect(await store.load(), isNull);
  });

  test('a working token connects and is saved', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SettingsStore(prefs: () async => SharedPreferences.getInstance());
    final controller = AppController(
      caps: AppCapabilities.desktop,
      store: store,
      open: (_) => FakeApi(),
    );
    addTearDown(controller.dispose);

    final settings = ConnectionSettings(baseUrl: 'http://127.0.0.1:7070', token: 'pvps_test');
    expect(await controller.connect(settings), isTrue);
    expect(controller.connected, isTrue);
    expect(controller.error, isNull);
    expect((await store.load())?.token, 'pvps_test');
  });
}
