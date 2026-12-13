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
    // The automatic restore of a saved pairing is the path that may clear it.
    expect(await controller.connect(settings, persist: false, silent: true), isFalse);
    expect(controller.connected, isFalse);
    expect(controller.error, contains('pairing expired'));
    expect(await store.load(), isNull);
  });

  test('a wrong manual token keeps the saved pairing', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SettingsStore(prefs: () async => SharedPreferences.getInstance());
    const good = ConnectionSettings(baseUrl: 'http://127.0.0.1:7070', token: 'pvps_saved');
    await store.save(good);
    final controller = AppController(
      caps: AppCapabilities.desktop,
      store: store,
      open: (_) => _StaleTokenApi(),
    );
    addTearDown(controller.dispose);

    // Someone types a stale token for the same node: that says nothing about
    // the pairing already on disk, so it must survive.
    const typed = ConnectionSettings(baseUrl: 'http://127.0.0.1:7071', token: 'pvps_typo');
    expect(await controller.connect(typed), isFalse);
    expect(controller.error, contains('pairing expired'));
    expect((await store.load())?.token, 'pvps_saved');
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
