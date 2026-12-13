/// Wire models for the PeerVPS node API.
///
/// Field names mirror the node's JSON (`serde(rename_all = "camelCase")`), so
/// this file is the Dart half of the contract the Rust engine owns.
library;

int _asInt(Object? v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

double _asDouble(Object? v, [double fallback = 0]) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? fallback;
  return fallback;
}

String _asString(Object? v, [String fallback = '']) => v is String ? v : fallback;

Map<String, dynamic> _asMap(Object? v) => v is Map<String, dynamic> ? v : const {};

List<Map<String, dynamic>> _asMaps(Object? v) =>
    v is List ? v.whereType<Map<String, dynamic>>().toList(growable: false) : const [];

/// µcredits: 1 credit = 1_000_000. Always integers.
typedef Micros = int;

class Health {
  final String status;
  final String nodeId;
  final String hypervisor;
  final String version;

  const Health({required this.status, required this.nodeId, required this.hypervisor, required this.version});

  factory Health.fromJson(Map<String, dynamic> json) => Health(
        status: _asString(json['status'], 'unknown'),
        nodeId: _asString(json['nodeId']),
        hypervisor: _asString(json['hypervisor']),
        version: _asString(json['version']),
      );
}

class HostMetrics {
  final double cpuLoadPct;
  final double cpuTempC;
  final int memUsedMib;
  final int memTotalMib;
  final int runningVms;
  final double slaPct;
  final int netRxBps;
  final int netTxBps;

  const HostMetrics({
    required this.cpuLoadPct,
    required this.cpuTempC,
    required this.memUsedMib,
    required this.memTotalMib,
    required this.runningVms,
    required this.slaPct,
    required this.netRxBps,
    required this.netTxBps,
  });

  int get netBps => netRxBps + netTxBps;

  factory HostMetrics.fromJson(Map<String, dynamic> json) => HostMetrics(
        cpuLoadPct: _asDouble(json['cpuLoadPct']),
        cpuTempC: _asDouble(json['cpuTempC']),
        memUsedMib: _asInt(json['memUsedMib']),
        memTotalMib: _asInt(json['memTotalMib']),
        runningVms: _asInt(json['runningVms']),
        slaPct: _asDouble(json['slaPct']),
        netRxBps: _asInt(json['netRxBps']),
        netTxBps: _asInt(json['netTxBps']),
      );
}

class Offer {
  final String id;
  final String provider;
  final String region;
  final int vcpus;
  final int memMib;
  final int diskGib;
  final String accelerator;
  final String? acceleratorModel;
  final int vramMib;
  final Micros pricePerSec;
  final double slaPct;
  final bool confidential;
  final Micros collateralLocked;

  const Offer({
    required this.id,
    required this.provider,
    required this.region,
    required this.vcpus,
    required this.memMib,
    required this.diskGib,
    required this.accelerator,
    required this.acceleratorModel,
    required this.vramMib,
    required this.pricePerSec,
    required this.slaPct,
    required this.confidential,
    required this.collateralLocked,
  });

  factory Offer.fromJson(Map<String, dynamic> json) => Offer(
        id: _asString(json['id']),
        provider: _asString(json['provider']),
        region: _asString(json['region']),
        vcpus: _asInt(json['vcpus']),
        memMib: _asInt(json['memMib']),
        diskGib: _asInt(json['diskGib']),
        accelerator: _asString(json['accelerator'], 'none'),
        acceleratorModel: json['acceleratorModel'] as String?,
        vramMib: _asInt(json['vramMib']),
        pricePerSec: _asInt(json['pricePerSec']),
        slaPct: _asDouble(json['slaPct'], 100),
        confidential: json['confidential'] == true,
        collateralLocked: _asInt(json['collateralLocked']),
      );
}

class AcceleratorRequest {
  final String kind;
  final int slices;
  final int? minVramMib;

  const AcceleratorRequest({required this.kind, this.slices = 1, this.minVramMib});

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'slices': slices,
        if (minVramMib != null) 'minVramMib': minVramMib,
      };
}

class VmSpec {
  final int vcpus;
  final int memMib;
  final int diskGib;
  final String image;
  final AcceleratorRequest? accelerator;
  final bool confidential;

  const VmSpec({
    required this.vcpus,
    required this.memMib,
    required this.diskGib,
    required this.image,
    this.accelerator,
    this.confidential = false,
  });

  Map<String, dynamic> toJson() => {
        'vcpus': vcpus,
        'memMib': memMib,
        'diskGib': diskGib,
        'image': image,
        if (accelerator != null) 'accelerator': accelerator!.toJson(),
        'confidential': confidential,
      };

  factory VmSpec.fromJson(Map<String, dynamic> json) {
    final accel = json['accelerator'];
    return VmSpec(
      vcpus: _asInt(json['vcpus']),
      memMib: _asInt(json['memMib']),
      diskGib: _asInt(json['diskGib']),
      image: _asString(json['image']),
      accelerator: accel is Map<String, dynamic>
          ? AcceleratorRequest(
              kind: _asString(accel['kind'], 'none'),
              slices: _asInt(accel['slices'], 1),
              minVramMib: accel['minVramMib'] == null ? null : _asInt(accel['minVramMib']),
            )
          : null,
      confidential: json['confidential'] == true,
    );
  }
}

class AcceleratorPartition {
  final String deviceId;
  final String kind;
  final int slices;
  final int vramMib;

  const AcceleratorPartition({
    required this.deviceId,
    required this.kind,
    required this.slices,
    required this.vramMib,
  });

  factory AcceleratorPartition.fromJson(Map<String, dynamic> json) => AcceleratorPartition(
        deviceId: _asString(json['deviceId']),
        kind: _asString(json['kind'], 'none'),
        slices: _asInt(json['slices']),
        vramMib: _asInt(json['vramMib']),
      );
}

class Placement {
  final List<int> pinnedCores;
  final int memMib;
  final int diskGib;
  final AcceleratorPartition? accelerator;

  const Placement({required this.pinnedCores, required this.memMib, required this.diskGib, this.accelerator});

  factory Placement.fromJson(Map<String, dynamic> json) {
    final accel = json['accelerator'];
    return Placement(
      pinnedCores: json['pinnedCores'] is List ? (json['pinnedCores'] as List).map((e) => _asInt(e)).toList() : const [],
      memMib: _asInt(json['memMib']),
      diskGib: _asInt(json['diskGib']),
      accelerator: accel is Map<String, dynamic> ? AcceleratorPartition.fromJson(accel) : null,
    );
  }
}

class VmRecord {
  final String id;
  final VmSpec spec;
  final Placement placement;
  final String state;

  const VmRecord({required this.id, required this.spec, required this.placement, required this.state});

  factory VmRecord.fromJson(Map<String, dynamic> json) => VmRecord(
        id: _asString(json['id']),
        spec: VmSpec.fromJson(_asMap(json['spec'])),
        placement: Placement.fromJson(_asMap(json['placement'])),
        state: _asString(json['state']),
      );
}

class Instance {
  final String id;
  final String vm;
  final String renter;
  final String offerId;
  final VmSpec spec;
  final String state;
  final String virtualIp;
  final Micros pricePerSec;
  final int createdAt;
  final String? host;

  const Instance({
    required this.id,
    required this.vm,
    required this.renter,
    required this.offerId,
    required this.spec,
    required this.state,
    required this.virtualIp,
    required this.pricePerSec,
    required this.createdAt,
    this.host,
  });

  bool get running => state == 'running';
  bool get terminated => state == 'terminated';

  factory Instance.fromJson(Map<String, dynamic> json) => Instance(
        id: _asString(json['id']),
        vm: _asString(json['vm']),
        renter: _asString(json['renter']),
        offerId: _asString(json['offerId']),
        spec: VmSpec.fromJson(_asMap(json['spec'])),
        state: _asString(json['state']),
        virtualIp: _asString(json['virtualIp']),
        pricePerSec: _asInt(json['pricePerSec']),
        createdAt: _asInt(json['createdAt']),
        host: json['host'] as String?,
      );
}

class LedgerEntry {
  final int id;
  final String account;
  final Micros delta;
  final Micros balanceAfter;
  final String kind;
  final String? reference;
  final int at;

  const LedgerEntry({
    required this.id,
    required this.account,
    required this.delta,
    required this.balanceAfter,
    required this.kind,
    required this.reference,
    required this.at,
  });

  factory LedgerEntry.fromJson(Map<String, dynamic> json) => LedgerEntry(
        id: _asInt(json['id']),
        account: _asString(json['account']),
        delta: _asInt(json['delta']),
        balanceAfter: _asInt(json['balanceAfter']),
        kind: _asString(json['kind']),
        reference: json['reference'] as String?,
        at: _asInt(json['at']),
      );
}

class AccountSummary {
  final String account;
  final Micros balance;
  final List<LedgerEntry> history;

  const AccountSummary({required this.account, required this.balance, required this.history});

  factory AccountSummary.fromJson(Map<String, dynamic> json) => AccountSummary(
        account: _asString(json['account']),
        balance: _asInt(json['balance']),
        history: _asMaps(json['history']).map(LedgerEntry.fromJson).toList(growable: false),
      );
}

class CollateralState {
  final String provider;
  final Micros locked;
  final Micros minimum;
  final bool eligible;

  const CollateralState({
    required this.provider,
    required this.locked,
    required this.minimum,
    required this.eligible,
  });

  factory CollateralState.fromJson(Map<String, dynamic> json) => CollateralState(
        provider: _asString(json['provider']),
        locked: _asInt(json['locked']),
        minimum: _asInt(json['minimum']),
        eligible: json['eligible'] == true,
      );
}

class HostAllocation {
  final int maxCores;
  final int maxMemMib;
  final int maxDiskGib;
  final bool gpuEnabled;
  final Micros pricePerCoreSec;

  const HostAllocation({
    required this.maxCores,
    required this.maxMemMib,
    required this.maxDiskGib,
    required this.gpuEnabled,
    required this.pricePerCoreSec,
  });

  HostAllocation copyWith({
    int? maxCores,
    int? maxMemMib,
    int? maxDiskGib,
    bool? gpuEnabled,
    Micros? pricePerCoreSec,
  }) =>
      HostAllocation(
        maxCores: maxCores ?? this.maxCores,
        maxMemMib: maxMemMib ?? this.maxMemMib,
        maxDiskGib: maxDiskGib ?? this.maxDiskGib,
        gpuEnabled: gpuEnabled ?? this.gpuEnabled,
        pricePerCoreSec: pricePerCoreSec ?? this.pricePerCoreSec,
      );

  Map<String, dynamic> toJson() => {
        'maxCores': maxCores,
        'maxMemMib': maxMemMib,
        'maxDiskGib': maxDiskGib,
        'gpuEnabled': gpuEnabled,
        'pricePerCoreSec': pricePerCoreSec,
      };

  factory HostAllocation.fromJson(Map<String, dynamic> json) => HostAllocation(
        maxCores: _asInt(json['maxCores']),
        maxMemMib: _asInt(json['maxMemMib']),
        maxDiskGib: _asInt(json['maxDiskGib']),
        gpuEnabled: json['gpuEnabled'] == true,
        pricePerCoreSec: _asInt(json['pricePerCoreSec']),
      );
}

class HostSnapshot {
  final HostAllocation allocation;
  final int hostCores;
  final int hostMemMib;
  final int freeCores;
  final int freeMemMib;
  final int freeDiskGib;
  final List<VmRecord> vms;
  final CollateralState collateral;
  final Micros earnings;
  final String hypervisor;
  final String? hypervisorNote;

  const HostSnapshot({
    required this.allocation,
    required this.hostCores,
    required this.hostMemMib,
    required this.freeCores,
    required this.freeMemMib,
    required this.freeDiskGib,
    required this.vms,
    required this.collateral,
    required this.earnings,
    required this.hypervisor,
    required this.hypervisorNote,
  });

  factory HostSnapshot.fromJson(Map<String, dynamic> json) => HostSnapshot(
        allocation: HostAllocation.fromJson(_asMap(json['allocation'])),
        hostCores: _asInt(json['hostCores']),
        hostMemMib: _asInt(json['hostMemMib']),
        freeCores: _asInt(json['freeCores']),
        freeMemMib: _asInt(json['freeMemMib']),
        freeDiskGib: _asInt(json['freeDiskGib']),
        vms: _asMaps(json['vms']).map(VmRecord.fromJson).toList(growable: false),
        collateral: CollateralState.fromJson(_asMap(json['collateral'])),
        earnings: _asInt(json['earnings']),
        hypervisor: _asString(json['hypervisor']),
        hypervisorNote: json['hypervisorNote'] as String?,
      );
}

class GuestAccess {
  final String sshHost;
  final int sshPort;
  final String user;
  final String? password;
  final bool windows;
  final String? rdp;
  final String? display;
  final String? displayPassword;

  const GuestAccess({
    required this.sshHost,
    required this.sshPort,
    required this.user,
    required this.password,
    required this.windows,
    required this.rdp,
    required this.display,
    required this.displayPassword,
  });

  String get command => windows
      ? (rdp ?? '')
      : 'ssh -p $sshPort ${user.isEmpty ? '' : '$user@'}$sshHost';

  factory GuestAccess.fromJson(Map<String, dynamic> json) => GuestAccess(
        sshHost: _asString(json['sshHost']),
        sshPort: _asInt(json['sshPort']),
        user: _asString(json['user']),
        password: json['password'] as String?,
        windows: json['windows'] == true,
        rdp: json['rdp'] as String?,
        display: json['display'] as String?,
        displayPassword: json['displayPassword'] as String?,
      );
}

class CatalogImage {
  final String name;
  final String title;

  const CatalogImage({required this.name, required this.title});

  factory CatalogImage.fromJson(Map<String, dynamic> json) =>
      CatalogImage(name: _asString(json['name']), title: _asString(json['title']));
}

class IsoInfo {
  final String label;
  final bool windows;
  final String? arch;

  const IsoInfo({required this.label, required this.windows, this.arch});

  factory IsoInfo.fromJson(Map<String, dynamic> json) =>
      IsoInfo(label: _asString(json['label']), windows: json['windows'] == true, arch: json['arch'] as String?);
}

class LocalImage {
  final String name;
  final int sizeBytes;
  final String kind;
  final IsoInfo? iso;

  const LocalImage({required this.name, required this.sizeBytes, required this.kind, this.iso});

  factory LocalImage.fromJson(Map<String, dynamic> json) {
    final iso = json['iso'];
    return LocalImage(
      name: _asString(json['name']),
      sizeBytes: _asInt(json['sizeBytes']),
      kind: _asString(json['kind'], 'disk'),
      iso: iso is Map<String, dynamic> ? IsoInfo.fromJson(iso) : null,
    );
  }
}

class DownloadInfo {
  final int done;
  final int? total;
  final String? error;
  final bool import;

  const DownloadInfo({required this.done, this.total, this.error, this.import = false});

  bool get running => error == null;
  double? get fraction => total != null && total! > 0 ? (done / total!).clamp(0.0, 1.0) : null;

  factory DownloadInfo.fromJson(Map<String, dynamic> json) => DownloadInfo(
        done: _asInt(json['done']),
        total: json['total'] == null ? null : _asInt(json['total']),
        error: json['error'] as String?,
        import: json['import'] == true,
      );
}

class Images {
  final String dir;
  final List<LocalImage> installed;
  final List<CatalogImage> catalog;
  final Map<String, DownloadInfo> downloads;

  const Images({required this.dir, required this.installed, required this.catalog, required this.downloads});

  factory Images.fromJson(Map<String, dynamic> json) => Images(
        dir: _asString(json['dir']),
        installed: _asMaps(json['installed']).map(LocalImage.fromJson).toList(growable: false),
        catalog: _asMaps(json['catalog']).map(CatalogImage.fromJson).toList(growable: false),
        downloads: _asMap(json['downloads']).map((k, v) => MapEntry(k, DownloadInfo.fromJson(_asMap(v)))),
      );
}

class FailoverTransition {
  final String peer;
  final String phase;
  final int missedHeartbeats;
  final List<String> movedVips;
  final int atMs;

  const FailoverTransition({
    required this.peer,
    required this.phase,
    required this.missedHeartbeats,
    required this.movedVips,
    required this.atMs,
  });

  factory FailoverTransition.fromJson(Map<String, dynamic> json) => FailoverTransition(
        peer: _asString(json['peer']),
        phase: _asString(json['phase'], 'healthy'),
        missedHeartbeats: _asInt(json['missedHeartbeats']),
        movedVips: json['movedVips'] is List ? (json['movedVips'] as List).map((e) => '$e').toList() : const [],
        atMs: _asInt(json['atMs']),
      );
}

class TopologyNode {
  final String id;
  final String label;
  final String role;
  final String endpoint;
  final bool alive;

  const TopologyNode({
    required this.id,
    required this.label,
    required this.role,
    required this.endpoint,
    required this.alive,
  });

  factory TopologyNode.fromJson(Map<String, dynamic> json) => TopologyNode(
        id: _asString(json['id']),
        label: _asString(json['label']),
        role: _asString(json['role'], 'client'),
        endpoint: _asString(json['endpoint']),
        alive: json['alive'] == true,
      );
}

class Topology {
  final List<TopologyNode> nodes;
  final String virtualIp;
  final String? activePeer;
  final int heartbeatMs;

  const Topology({required this.nodes, required this.virtualIp, required this.activePeer, required this.heartbeatMs});

  factory Topology.fromJson(Map<String, dynamic> json) => Topology(
        nodes: _asMaps(json['nodes']).map(TopologyNode.fromJson).toList(growable: false),
        virtualIp: _asString(json['virtualIp']),
        activePeer: json['activePeer'] as String?,
        heartbeatMs: _asInt(json['heartbeatMs']),
      );
}

class PeerFlows {
  final Micros paid;
  final Micros earned;

  const PeerFlows({required this.paid, required this.earned});

  factory PeerFlows.fromJson(Map<String, dynamic> json) =>
      PeerFlows(paid: _asInt(json['paid']), earned: _asInt(json['earned']));
}

class PeerInfo {
  final String id;
  final String publicKey;
  final String? address;
  final bool trusted;
  final String status;
  final List<Offer> offers;
  final int? lastSeen;
  final String? error;
  final PeerFlows flows;

  const PeerInfo({
    required this.id,
    required this.publicKey,
    required this.address,
    required this.trusted,
    required this.status,
    required this.offers,
    required this.lastSeen,
    required this.error,
    required this.flows,
  });

  factory PeerInfo.fromJson(Map<String, dynamic> json) => PeerInfo(
        id: _asString(json['id']),
        publicKey: _asString(json['publicKey']),
        address: json['address'] as String?,
        trusted: json['trusted'] == true,
        status: _asString(json['status'], 'unreachable'),
        offers: _asMaps(json['offers']).map(Offer.fromJson).toList(growable: false),
        lastSeen: json['lastSeen'] == null ? null : _asInt(json['lastSeen']),
        error: json['error'] as String?,
        flows: PeerFlows.fromJson(_asMap(json['flows'])),
      );
}

class InternetStatus {
  final String state;
  final String? address;
  final String? detail;

  const InternetStatus({required this.state, this.address, this.detail});

  factory InternetStatus.fromJson(Map<String, dynamic> json) => InternetStatus(
        state: _asString(json['state'], 'off'),
        address: json['address'] as String?,
        detail: json['detail'] as String?,
      );
}

class RelayStatus {
  final String state;
  final String? address;
  final String? detail;

  const RelayStatus({required this.state, this.address, this.detail});

  factory RelayStatus.fromJson(Map<String, dynamic> json) => RelayStatus(
        state: _asString(json['state'], 'off'),
        address: json['address'] as String?,
        detail: json['detail'] as String?,
      );
}

class NearbyPeer {
  final String id;
  final String invite;
  final int lastSeen;

  const NearbyPeer({required this.id, required this.invite, required this.lastSeen});

  factory NearbyPeer.fromJson(Map<String, dynamic> json) => NearbyPeer(
        id: _asString(json['id']),
        invite: _asString(json['invite']),
        lastSeen: _asInt(json['lastSeen']),
      );
}

class PeerOverview {
  final String id;
  final String? listen;
  final String? invite;
  final String? internetInvite;
  final InternetStatus internet;
  final String? relayInvite;
  final RelayStatus relay;
  final List<NearbyPeer> nearby;
  final List<PeerInfo> peers;

  const PeerOverview({
    required this.id,
    required this.listen,
    required this.invite,
    required this.internetInvite,
    required this.internet,
    required this.relayInvite,
    required this.relay,
    required this.nearby,
    required this.peers,
  });

  factory PeerOverview.fromJson(Map<String, dynamic> json) => PeerOverview(
        id: _asString(json['id']),
        listen: json['listen'] as String?,
        invite: json['invite'] as String?,
        internetInvite: json['internetInvite'] as String?,
        internet: InternetStatus.fromJson(_asMap(json['internet'])),
        relayInvite: json['relayInvite'] as String?,
        relay: RelayStatus.fromJson(_asMap(json['relay'])),
        nearby: _asMaps(json['nearby']).map(NearbyPeer.fromJson).toList(growable: false),
        peers: _asMaps(json['peers']).map(PeerInfo.fromJson).toList(growable: false),
      );
}

class WebhookOutcome {
  final Micros? balance;
  final bool duplicate;

  const WebhookOutcome({this.balance, this.duplicate = false});

  factory WebhookOutcome.fromJson(Object? json) {
    if (json is String && json == 'duplicate') return const WebhookOutcome(duplicate: true);
    if (json is Map<String, dynamic>) {
      final credited = json['credited'];
      if (credited is Map<String, dynamic>) return WebhookOutcome(balance: _asInt(credited['balance']));
    }
    return const WebhookOutcome();
  }
}

/// One discrete update from the node's event stream.
sealed class LiveEvent {
  const LiveEvent();
}

class MetricsEvent extends LiveEvent {
  final HostMetrics metrics;
  const MetricsEvent(this.metrics);
}

class BalanceEvent extends LiveEvent {
  final String account;
  final Micros balance;
  const BalanceEvent(this.account, this.balance);
}

class FailoverEvent extends LiveEvent {
  final FailoverTransition transition;
  const FailoverEvent(this.transition);
}

class RouteEvent extends LiveEvent {
  final String virtualIp;
  final String peer;
  final String endpoint;
  const RouteEvent(this.virtualIp, this.peer, this.endpoint);
}

class VmStateEvent extends LiveEvent {
  final String vm;
  final String state;
  const VmStateEvent(this.vm, this.state);
}

class OtherEvent extends LiveEvent {
  final String type;
  final Map<String, dynamic> raw;
  const OtherEvent(this.type, this.raw);
}

/// Parse one SSE frame. Returns `null` for frames this client does not know.
LiveEvent? parseLiveEvent(Map<String, dynamic> json) {
  switch (json['type']) {
    case 'metrics':
      return MetricsEvent(HostMetrics.fromJson(json));
    case 'balance':
      return BalanceEvent(_asString(json['account']), _asInt(json['balance']));
    case 'failover':
      return FailoverEvent(FailoverTransition.fromJson(json));
    case 'routeChanged':
      return RouteEvent(_asString(json['virtualIp']), _asString(json['peer']), _asString(json['endpoint']));
    case 'vmState':
      return VmStateEvent(_asString(json['vm']), _asString(json['state']));
    case final String type:
      return OtherEvent(type, json);
    default:
      return null;
  }
}
