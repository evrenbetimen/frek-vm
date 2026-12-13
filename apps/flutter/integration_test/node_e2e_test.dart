// Live end-to-end check against a running node. Not part of `flutter test`:
//
//   peervps serve --hypervisor qemu
//   cd apps/flutter && flutter test integration_test -d macos
//
// Override the node with --dart-define=PEERVPS_API=… and PEERVPS_KEY=….
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:peervps/app/app.dart';
import 'package:peervps/app/app_controller.dart';
import 'package:peervps/core/api.dart';
import 'package:peervps/core/models.dart';
import 'package:peervps/core/pair.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const base = String.fromEnvironment('PEERVPS_API', defaultValue: 'http://127.0.0.1:7070');
  // Pass the key `peervps serve` printed: --dart-define=PEERVPS_KEY=pvps_…
  const token = String.fromEnvironment('PEERVPS_KEY');
  const settings = ConnectionSettings(baseUrl: base, token: token);

  testWidgets('node lifecycle: deploy → console → scale to zero → terminate', (tester) async {
    final api = ApiClient(settings);
    final health = await api.health();
    expect(health.status, 'ok');

    final offers = await api.offers(sort: 'price');
    expect(offers, isNotEmpty);
    Offer? local;
    for (final offer in offers) {
      if (offer.id == 'this-machine') local = offer;
    }
    final chosen = local ?? offers.first;

    final image = await _usableImage(api);
    final deployed = await api.deploy(
      chosen.id,
      VmSpec(vcpus: 1, memMib: 1024, diskGib: 10, image: image),
    );
    expect(deployed.state, 'running');
    expect((await api.instances()).any((i) => i.id == deployed.id), isTrue);

    final console = await api.console(deployed.id);
    expect(console, isNotNull, reason: 'the QEMU backend captures a serial console');

    expect((await api.scale(deployed.id, 0)).state, 'scaledToZero');
    expect((await api.scale(deployed.id, 1)).state, 'running');
    expect((await api.terminate(deployed.id)).state, 'terminated');
  });

  testWidgets('the app connects to the live node and renders host + console', (tester) async {
    final controller = AppController();
    await tester.pumpWidget(PeerVpsApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.text('Connect'), findsOneWidget);

    expect(await controller.connect(settings), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Resources offered to the network'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.terminal_outlined));
    await tester.pumpAndSettle();
    expect(find.text('1 · Template'), findsOneWidget);
    expect(find.text('this-machine'), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}

/// The first installed cloud image, so the test runs on a real QEMU node too.
Future<String> _usableImage(ApiClient api) async {
  try {
    final images = await api.images();
    for (final local in images.installed) {
      if (local.kind == 'disk') return local.name;
    }
  } on ApiException {
    // The mock backend still deploys catalog images.
  }
  return 'ubuntu-24.04';
}
