import 'dart:async';

import 'package:peervps/core/api.dart';
import 'package:peervps/core/models.dart';
import 'package:peervps/core/pair.dart';

ConnectionSettings testSettings() =>
    const ConnectionSettings(baseUrl: 'http://127.0.0.1:7070', token: 'pvps_test');

const testHealth = Health(status: 'ok', nodeId: 'node-abcdef123456', hypervisor: 'qemu', version: '0.3.1');

Offer offerFixture(String id, {int vcpus = 2, int price = 150000000, String accelerator = 'none'}) => Offer.fromJson({
      'id': id,
      'provider': 'node-abcdef123456',
      'region': 'local',
      'vcpus': vcpus,
      'memMib': 4096,
      'diskGib': 20,
      'accelerator': accelerator,
      'acceleratorModel': accelerator == 'gpu' ? 'Simulated GPU' : null,
      'vramMib': accelerator == 'gpu' ? 24576 : 0,
      'pricePerSec': price,
      'slaPct': 100.0,
      'confidential': false,
      'collateralLocked': 150000000,
    });

Instance instanceFixture(String id, {String state = 'running', String image = 'ubuntu-24.04'}) => Instance.fromJson({
      'id': id,
      'vm': id,
      'renter': 'demo-agent',
      'offerId': 'this-machine',
      'spec': {'vcpus': 2, 'memMib': 4096, 'diskGib': 20, 'image': image, 'confidential': false},
      'state': state,
      'virtualIp': '10.147.0.2',
      'pricePerSec': 300000000,
      'createdAt': 1765570000,
    });

HostSnapshot hostSnapshotFixture() => HostSnapshot.fromJson({
      'allocation': {
        'maxCores': 6,
        'maxMemMib': 16384,
        'maxDiskGib': 100,
        'gpuEnabled': true,
        'pricePerCoreSec': 150,
      },
      'hostCores': 12,
      'hostMemMib': 32768,
      'freeCores': 4,
      'freeMemMib': 8192,
      'freeDiskGib': 80,
      'vms': [
        {
          'id': 'vm-11111111',
          'spec': {'vcpus': 2, 'memMib': 2048, 'diskGib': 20, 'image': 'ubuntu-24.04', 'confidential': false},
          'placement': {
            'pinnedCores': [0, 1],
            'memMib': 2048,
            'diskGib': 20,
            'accelerator': null,
          },
          'state': 'running',
        },
      ],
      'collateral': {
        'provider': 'node-abcdef123456',
        'locked': 150000000,
        'minimum': 100000000,
        'eligible': true,
      },
      'earnings': 250000000,
      'hypervisor': 'qemu',
      'hypervisorNote': null,
    });

AccountSummary accountSummaryFixture() => AccountSummary.fromJson({
      'account': 'demo-agent',
      'balance': 50000000,
      'history': [
        {
          'id': 1,
          'account': 'demo-agent',
          'delta': 50000000,
          'balanceAfter': 50000000,
          'kind': 'top_up',
          'reference': 'evt_desktop_1',
          'at': 1765570000,
        },
        {
          'id': 2,
          'account': 'demo-agent',
          'delta': -150,
          'balanceAfter': 49999850,
          'kind': 'usage',
          'reference': 'inst#1',
          'at': 1765570600,
        },
      ],
    });

Images imagesFixture() => Images.fromJson({
      'dir': '/tmp/images',
      'installed': [
        {'name': 'ubuntu-24.04', 'sizeBytes': 644245094, 'kind': 'disk'},
      ],
      'catalog': [
        {'name': 'ubuntu-24.04', 'title': 'Ubuntu 24.04 LTS'},
        {'name': 'debian-13', 'title': 'Debian 13'},
      ],
      'downloads': {
        'debian-13': {'done': 10, 'total': 100},
      },
    });

Topology topologyFixture() => Topology.fromJson({
      'nodes': [
        {'id': 'client', 'label': 'You (client)', 'role': 'client', 'endpoint': 'nat:symmetric', 'alive': true},
        {'id': 'host-b', 'label': 'Frankfurt', 'role': 'primary', 'endpoint': '198.51.100.2:51820', 'alive': true},
        {'id': 'host-c', 'label': 'Amsterdam', 'role': 'standby', 'endpoint': '198.51.100.3:51820', 'alive': true},
      ],
      'virtualIp': '10.147.0.200',
      'activePeer': 'host-b',
      'heartbeatMs': 1000,
    });

PeerOverview peersFixture() => PeerOverview.fromJson({
      'id': 'node-abcdef123456',
      'listen': '0.0.0.0:7071',
      'invite': 'pv-abcdef@192.168.1.20:7071',
      'internetInvite': null,
      'internet': {'state': 'off', 'address': null, 'detail': null},
      'relayInvite': null,
      'relay': {'state': 'off', 'address': null, 'detail': null},
      'nearby': [
        {'id': 'pv-friend', 'invite': 'pv-friend@192.168.1.21:7071', 'lastSeen': 1765570000},
      ],
      'peers': [
        {
          'id': 'pv-remote',
          'publicKey': 'abc',
          'address': '192.168.1.22:7071',
          'trusted': true,
          'status': 'online',
          'offers': [],
          'lastSeen': 1765570000,
          'error': null,
          'flows': {'paid': 1000000, 'earned': 0},
        },
      ],
    });

GuestAccess guestAccessFixture() => GuestAccess.fromJson({
      'sshHost': '127.0.0.1',
      'sshPort': 2222,
      'user': 'peervps',
      'password': 'secret',
      'windows': false,
      'rdp': null,
      'display': null,
      'displayPassword': null,
    });

/// In-memory node for widget tests. Every call is recorded so tests can assert
/// that a tap reached the API.
class FakeApi implements NodeApi {
  final List<Instance> fleet;
  final List<Offer> offersList;
  final List<int> topUps = [];
  final List<(String, VmSpec)> deploys = [];
  final List<(String, int)> scales = [];
  final List<String> terminated = [];
  final List<String> consoles = ['ubuntu login: '];

  FakeApi({
    List<Instance>? instances,
    List<Offer>? offers,
  })  : fleet = [...?instances],
        offersList = offers ?? [offerFixture('this-machine'), offerFixture('ams-4090-2', accelerator: 'gpu')];

  @override
  Future<Health> health() async => testHealth;

  @override
  Future<HostSnapshot> host() async => hostSnapshotFixture();

  @override
  Future<HostAllocation> setAllocation(HostAllocation allocation) async => allocation;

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
    return offersList
        .where((o) => accelerator == null || accelerator == 'none' || o.accelerator == accelerator)
        .toList();
  }

  @override
  Future<Instance> deploy(String offerId, VmSpec spec) async {
    deploys.add((offerId, spec));
    final created = instanceFixture('inst-${fleet.length + 1}', image: spec.image);
    fleet.add(created);
    return created;
  }

  @override
  Future<List<Instance>> instances() async => List.of(fleet);

  @override
  Future<Instance> scale(String id, int replicas) async {
    scales.add((id, replicas));
    final index = fleet.indexWhere((i) => i.id == id);
    final scaled = instanceFixture(id, state: replicas == 0 ? 'scaledToZero' : 'running', image: fleet[index].spec.image);
    fleet[index] = scaled;
    return scaled;
  }

  @override
  Future<Instance> terminate(String id) async {
    terminated.add(id);
    final index = fleet.indexWhere((i) => i.id == id);
    final gone = instanceFixture(id, state: 'terminated', image: fleet[index].spec.image);
    fleet[index] = gone;
    return gone;
  }

  @override
  Future<AccountSummary> account() async => accountSummaryFixture();

  @override
  Future<WebhookOutcome> topUp(int amount) async {
    topUps.add(amount);
    return const WebhookOutcome(balance: 55000000);
  }

  @override
  Future<GuestAccess?> access(String id) async => guestAccessFixture();

  @override
  Future<String?> console(String id) async => consoles.isEmpty ? null : consoles.last;

  @override
  Future<void> sendConsole(String id, String data) async {}

  @override
  Future<Images> images() async => imagesFixture();

  @override
  Future<void> pullImage(String name) async {}

  @override
  Future<String> importImage(String path) async => 'imported';

  @override
  Future<Topology> topology() async => topologyFixture();

  @override
  Future<Topology> killPeer(String peer) async => topologyFixture();

  @override
  Future<Topology> restorePeer(String peer) async => topologyFixture();

  @override
  Future<PeerOverview> peers() async => peersFixture();

  @override
  Future<PeerInfo> addPeer(String address) async => peersFixture().peers.first;

  @override
  Future<PeerInfo> approvePeer(String id) async => peersFixture().peers.first;

  @override
  Future<void> removePeer(String id) async {}

  @override
  Future<InternetStatus> setInternet(bool enabled) async => const InternetStatus(state: 'off');

  @override
  Future<RelayStatus> setRelay(String? address) async => const RelayStatus(state: 'off');

  @override
  Stream<Map<String, dynamic>> events() => const Stream.empty();
}
