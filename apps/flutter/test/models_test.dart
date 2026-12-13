import 'package:flutter_test/flutter_test.dart';
import 'package:peervps/core/models.dart';

void main() {
  test('host snapshot parses allocation, guests and collateral', () {
    final snapshot = HostSnapshot.fromJson({
      'allocation': {
        'maxCores': 8,
        'maxMemMib': 16384,
        'maxDiskGib': 100,
        'gpuEnabled': true,
        'pricePerCoreSec': 150,
      },
      'hostCores': 12,
      'hostMemMib': 32768,
      'freeCores': 6,
      'freeMemMib': 12288,
      'freeDiskGib': 90,
      'vms': [
        {
          'id': 'vm-1',
          'spec': {'vcpus': 2, 'memMib': 2048, 'diskGib': 20, 'image': 'ubuntu-24.04'},
          'placement': {
            'pinnedCores': [0, 1],
            'memMib': 2048,
            'diskGib': 20,
            'accelerator': null,
          },
          'state': 'running',
        },
      ],
      'collateral': {'provider': 'node-1', 'locked': 100, 'minimum': 50, 'eligible': true},
      'earnings': 250,
      'hypervisor': 'qemu',
      'hypervisorNote': null,
    });
    expect(snapshot.allocation.maxCores, 8);
    expect(snapshot.allocation.gpuEnabled, isTrue);
    expect(snapshot.vms.single.placement.pinnedCores, [0, 1]);
    expect(snapshot.collateral.eligible, isTrue);
    expect(snapshot.hypervisor, 'qemu');
    expect(snapshot.freeDiskGib, 90);
  });

  test('instances carry the peer host when rented remotely', () {
    final rented = Instance.fromJson({
      'id': 'inst-1',
      'vm': 'vm-1',
      'renter': 'demo-agent',
      'offerId': 'peer-offer',
      'spec': {'vcpus': 4, 'memMib': 8192, 'diskGib': 40, 'image': 'debian-13'},
      'state': 'scaledToZero',
      'virtualIp': '10.147.0.3',
      'pricePerSec': 300,
      'createdAt': 1,
      'host': 'pv-remote',
    });
    expect(rented.host, 'pv-remote');
    expect(rented.running, isFalse);
    expect(rented.spec.image, 'debian-13');
  });

  test('offers tolerate missing accelerator names', () {
    final offer = Offer.fromJson({
      'id': 'this-machine',
      'provider': 'node-1',
      'region': 'local',
      'vcpus': 6,
      'memMib': 16384,
      'diskGib': 100,
      'accelerator': 'none',
      'vramMib': 0,
      'pricePerSec': 900,
      'slaPct': 100,
      'confidential': false,
      'collateralLocked': 0,
    });
    expect(offer.acceleratorModel, isNull);
    expect(offer.pricePerSec, 900);
  });

  test('images parse downloads with and without totals', () {
    final images = Images.fromJson({
      'dir': '/tmp/images',
      'installed': [
        {'name': 'win11', 'sizeBytes': 5, 'kind': 'iso', 'iso': {'label': 'CCCOMA_X64FRE', 'windows': true, 'arch': 'x86_64'}},
      ],
      'catalog': [
        {'name': 'ubuntu-24.04', 'title': 'Ubuntu 24.04 LTS'},
      ],
      'downloads': {
        'ubuntu-24.04': {'done': 5, 'total': 10},
        'debian-13': {'done': 7, 'total': null, 'error': 'boom'},
      },
    });
    expect(images.installed.single.iso?.windows, isTrue);
    expect(images.downloads['ubuntu-24.04']!.fraction, 0.5);
    expect(images.downloads['debian-13']!.running, isFalse);
  });

  test('peer overview exposes invites, reachability and nearby machines', () {
    final overview = PeerOverview.fromJson({
      'id': 'node-1',
      'listen': '0.0.0.0:7071',
      'invite': 'pv-1@192.168.1.20:7071',
      'internetInvite': 'pv-1@1.2.3.4:7071',
      'internet': {'state': 'open', 'address': '1.2.3.4:7071', 'detail': null},
      'relayInvite': null,
      'relay': {'state': 'off', 'address': null, 'detail': null},
      'nearby': [
        {'id': 'pv-2', 'invite': 'pv-2@192.168.1.21:7071', 'lastSeen': 1},
      ],
      'peers': [
        {
          'id': 'pv-3',
          'publicKey': 'k',
          'address': null,
          'trusted': true,
          'status': 'waitingForApproval',
          'offers': [],
          'lastSeen': null,
          'error': null,
          'flows': {'paid': 3, 'earned': 4},
        },
      ],
    });
    expect(overview.internet.state, 'open');
    expect(overview.nearby.single.id, 'pv-2');
    expect(overview.peers.single.status, 'waitingForApproval');
    expect(overview.peers.single.flows.earned, 4);
  });

  test('webhook outcomes are either a credit or a duplicate', () {
    final credited = WebhookOutcome.fromJson({
      'credited': {'balance': 1234},
    });
    expect(credited.balance, 1234);
    expect(WebhookOutcome.fromJson('duplicate').duplicate, isTrue);
  });

  test('live events are tagged and dispatched', () {
    expect(parseLiveEvent({'type': 'metrics', 'cpuLoadPct': 12.5, 'netRxBps': 5, 'netTxBps': 5}),
        isA<MetricsEvent>());
    expect(parseLiveEvent({'type': 'balance', 'account': 'a', 'balance': 7}), isA<BalanceEvent>());
    expect(
        parseLiveEvent({
          'type': 'failover',
          'peer': 'host-b',
          'phase': 'suspect',
          'missedHeartbeats': 1,
          'movedVips': [],
          'atMs': 1,
        }),
        isA<FailoverEvent>());
    expect(parseLiveEvent({'type': 'routeChanged', 'virtualIp': 'v', 'peer': 'p', 'endpoint': 'e'}),
        isA<RouteEvent>());
    expect(parseLiveEvent({'type': 'vmState', 'vm': 'v', 'state': 'running'}), isA<VmStateEvent>());
    expect(parseLiveEvent({'type': 'futureThing'}), isA<OtherEvent>());
    expect(parseLiveEvent({'noType': true}), isNull);
  });

  test('guest access builds the SSH command', () {
    final access = GuestAccess.fromJson({
      'sshHost': '127.0.0.1',
      'sshPort': 2222,
      'user': 'peervps',
      'password': 'pw',
    });
    expect(access.command, 'ssh -p 2222 peervps@127.0.0.1');
  });
}
