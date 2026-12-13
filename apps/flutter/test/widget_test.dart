import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:peervps/app/app.dart';
import 'package:peervps/app/app_controller.dart';
import 'package:peervps/core/caps.dart';

import 'support/fake_api.dart';

Future<void> _pumpApp(
  WidgetTester tester, {
  required FakeApi api,
  AppCapabilities caps = AppCapabilities.desktop,
  Size size = const Size(1440, 1000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final controller = AppController.preview(
    api: api,
    settings: testSettings(),
    health: testHealth,
    caps: caps,
  );
  await tester.pumpWidget(PeerVpsApp(controller: controller));
  await tester.pumpAndSettle();
}

Future<void> _dispose(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

void main() {
  testWidgets('desktop shell lands on the host dashboard', (tester) async {
    final api = FakeApi();
    await _pumpApp(tester, api: api);

    expect(find.text('Resources offered to the network'), findsOneWidget);
    expect(find.text('Guest MicroVMs · 1'), findsOneWidget);
    expect(find.text('Peers · 1'), findsOneWidget);
    expect(find.text('Guest images'), findsOneWidget);
    expect(find.textContaining('Hypervisor: qemu'), findsOneWidget);

    await _dispose(tester);
  });

  testWidgets('console lists offers and deploys the selected template', (tester) async {
    final api = FakeApi();
    await _pumpApp(tester, api: api);

    await tester.tap(find.byIcon(Icons.terminal_outlined));
    await tester.pumpAndSettle();
    expect(find.text('1 · Template'), findsOneWidget);
    expect(find.text('3 · Offers · 2'), findsOneWidget);
    expect(find.text('this-machine'), findsOneWidget);

    await tester.tap(find.text('Deploy'));
    // The terminal opens after deploy and blinks, so pump a couple of frames
    // instead of waiting for the tree to settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(api.deploys, hasLength(1));
    expect(api.deploys.single.$1, 'this-machine');
    expect(api.deploys.single.$2.image, 'ubuntu-24.04');

    await _dispose(tester);
  });

  testWidgets('wallet tops up through the signed-webhook shortcut', (tester) async {
    final api = FakeApi();
    await _pumpApp(tester, api: api);

    await tester.tap(find.byIcon(Icons.account_balance_wallet_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Billing log'), findsOneWidget);
    expect(find.text('Top-up'), findsOneWidget);

    await tester.tap(find.text('+5 cr'));
    await tester.pumpAndSettle();
    expect(api.topUps, [5000000]);

    await _dispose(tester);
  });

  testWidgets('failover draws the overlay path and can kill a peer', (tester) async {
    final api = FakeApi();
    await _pumpApp(tester, api: api);

    await tester.tap(find.byIcon(Icons.hub_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Overlay path to 10.147.0.200'), findsOneWidget);
    expect(find.text('Kill Frankfurt'), findsOneWidget);

    await tester.tap(find.text('Kill Frankfurt'));
    await tester.pumpAndSettle();

    await _dispose(tester);
  });

  testWidgets('phones get renter tabs only', (tester) async {
    final api = FakeApi();
    await _pumpApp(tester, api: api, caps: AppCapabilities.mobile, size: const Size(430, 900));

    expect(find.text('Host'), findsNothing);
    expect(find.text('Console'), findsOneWidget);
    expect(find.text('Wallet'), findsOneWidget);
    expect(find.text('Peers'), findsOneWidget);
    expect(find.text('1 · Template'), findsOneWidget);

    await tester.tap(find.text('Peers'));
    await tester.pumpAndSettle();
    expect(find.text('pv-remote'), findsOneWidget);

    await _dispose(tester);
  });
}
