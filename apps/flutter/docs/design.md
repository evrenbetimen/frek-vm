# Frek VM client — design

`apps/flutter/` is the Frek VM client for macOS, Windows, Linux, iOS and Android.
It owns no product logic: the Rust node (`crates/peervps-core`, run with
`peervps serve`) is the source of truth for virtualization, networking, billing
and failover. The app is a typed HTTP/SSE client of that node and nothing else.

The Tauri app in `apps/desktop` is still present while parity is verified; this
app has no dependency on it (no Rust FFI, no Tauri crate, no `invoke`), so the
follow-up PR can remove `apps/desktop` without touching `apps/flutter`.

## Why HTTP instead of FFI

Every flow the UI needs is a node operation: offers, deploy, scale, terminate,
console, access, account, peers, host snapshot, images, failover. Expressing
them as REST keeps the engine headless and lets the same client work on a phone
against a node across the network — which is now the product: mobile is a renter
client, not a host.

Only two flows could not be expressed before this change, and both got explicit
HTTP endpoints rather than FFI:

| gap | solution |
|---|---|
| host snapshot / allocation | `GET /v1/host`, `PUT /v1/host/allocation` |
| local images (list/pull/import) | `GET /v1/images`, `POST /v1/images/{name}/pull`, `POST /v1/images/import` |
| failover topology, kill/restore | `GET /v1/failover`, `POST /v1/failover/peers/{id}/kill|restore` |
| event/metrics streaming (was a README stub) | `GET /v1/events` (server-sent events) |
| wallet top-up (the webhook needs a signature) | `POST /v1/account/top-up` |

`dart:ffi` and `flutter_rust_bridge` were rejected: they would duplicate the
engine in-process, only work where a node runs locally, and make the mobile
client impossible.

## Tauri command → Flutter path

All routes require `Authorization: Bearer <token>`, like the agent API.

| `commands.rs` / `images.rs` | node route | Dart |
|---|---|---|
| `get_host_snapshot` | `GET /v1/host` | `NodeApi.host` |
| `set_host_allocation` | `PUT /v1/host/allocation` | `NodeApi.setAllocation` |
| `list_offers` | `GET /v1/offers` | `NodeApi.offers` |
| `deploy_instance` | `POST /v1/instances` | `NodeApi.deploy` |
| `list_instances` | `GET /v1/instances` | `NodeApi.instances` |
| `scale_instance` | `POST /v1/instances/{id}/scale` | `NodeApi.scale` |
| `terminate_instance` | `DELETE /v1/instances/{id}` | `NodeApi.terminate` |
| `get_wallet` | `GET /v1/account` | `NodeApi.account` |
| `top_up` | `POST /v1/account/top-up` | `NodeApi.topUp` |
| `get_topology` | `GET /v1/failover` | `NodeApi.topology` |
| `kill_peer` / `restore_peer` | `POST /v1/failover/peers/{id}/…` | `NodeApi.killPeer` / `restorePeer` |
| `get_instance_access` | `GET /v1/instances/{id}/access` | `NodeApi.access` |
| `get_console` | `GET /v1/instances/{id}/console` | `NodeApi.console` |
| `send_console` | `POST /v1/instances/{id}/console` | `NodeApi.sendConsole` |
| `open_guest_screen` | `access.display` (`vnc://…`) opened with `url_launcher` | console view |
| `get_peers` | `GET /v1/peers` | `NodeApi.peers` |
| `add_peer` | `POST /v1/peers` | `NodeApi.addPeer` |
| `approve_peer` | `POST /v1/peers/{id}/approve` | `NodeApi.approvePeer` |
| `remove_peer` | `DELETE /v1/peers/{id}` | `NodeApi.removePeer` |
| `set_internet` | `PUT /v1/peers/internet` | `NodeApi.setInternet` |
| `set_relay` | `PUT /v1/peers/relay` | `NodeApi.setRelay` |
| `list_images` | `GET /v1/images` | `NodeApi.images` |
| `pull_image` | `POST /v1/images/{name}/pull` | `NodeApi.pullImage` |
| `import_image` | `POST /v1/images/import` (path picked with `file_selector`) | `NodeApi.importImage` |
| event pump (`node://batch`) | `GET /v1/events` (SSE) | `NodeApi.events` → `LiveController` |

The Tauri shell also picked a hypervisor, created the demo renter and published
the local offer at startup. The same setup now lives in `peervps_core::host`
(`Host::start`): default allocation (half the machine, floored at 2 cores and
4 GiB), `this-machine` offer, telemetry sampler, failover heartbeat loop. The
desktop's "QEMU missing, guests simulated" note is `host.hypervisorNote`.

## Live data: SSE with reconnect

`GET /v1/events` streams every `NodeEvent` as one SSE frame (`event:` = type,
`data:` = JSON). Metrics arrive at 4 Hz; balances, VM state, route changes and
failover transitions are discrete. The Dart `LiveController` reduces frames
into metrics, a 60 s CPU/network history, per-account balances, the latest
routes, the last sixty failover transitions and an event log.

Mobile networks drop. The controller reconnects with a capped exponential
backoff (1 s, 2 s, 4 s, … 10 s) and keeps showing the last state while it
retries; a reconnect is a fresh subscription, and every view also refreshes its
slow-changing data on a timer, so nothing depends on a single long-lived
connection. No polling fallback is needed for correctness: the SSE stream is a
latency optimisation, and all state is re-read from `/v1/...` on demand.

## Remote access and pairing (security boundary)

A node binds `127.0.0.1:7070` by default. That stays the recommendation for
desktop.

For a phone, `peervps serve` now has explicit opt-in remote access:

```bash
peervps serve --listen 0.0.0.0:7070 --tls
```

* **Bind option** — `--listen` is the existing flag; any non-loopback address is
  refused unless `--tls` is also passed. There is no unauthenticated mode: every
  route except `/v1/health` requires a bearer API key.
* **TLS** — `--tls` serves HTTPS with a self-signed certificate generated once
  per data directory (`tls/tls-cert.pem`, `tls/tls-key.pem`, mode 0600) and
  prints its SHA-256 fingerprint.
* **Pairing credential** — each `serve` run mints a fresh API key for the renter
  account (only its BLAKE3 hash is kept in memory) and prints:

  ```
  pairing: peervps://192.168.1.20:7070?token=pvps_…&pin=sha256:…
  ```

  The app parses the link, stores URL + token + pin, and pins the certificate:
  the HTTP client for that connection is built on a `SecurityContext` with no
  trusted roots, so every handshake reaches `badCertificateCallback`, which
  accepts exactly the certificate whose DER SHA-256 matches `pin` and rejects
  everything else. Public roots are dropped on purpose — with them, a valid
  certificate for the same host (or a trusted interception proxy) would pass
  normal validation, never reach the callback, and receive the bearer token.
  The pairing link is the trust anchor, not a CA.
* **No fixed demo credential on a served node.** The public `pvps_demo_key`
  that `Node::demo` registers is revoked before the router is mounted, so a
  served node answers only to the keys it printed for this run.
* **Restarting the node invalidates the pairing token.** Pair again; that is the
  point of a short-lived credential. The app proves the token against
  `/v1/account` before it enters the dashboard, so a dead key lands back on the
  pairing screen instead of a dashboard whose requests all 401.
* The pairing link is printed on stderr. Treat it like a password; it grants the
  renter account's API surface on that node.

What this exposes: the full `/v1` renter+host API (offers, instance lifecycle,
console and serial input, access credentials, account, peers, host allocation)
to anyone who has both the link and network reachability. It does not expose the
node's Tauri shell or the host filesystem beyond `POST /v1/images/import`'s
path argument — which is bearer-protected and validates the file as an ISO or
qcow2.

The existing peer/relay path stays the transport for node-to-node traffic; it is
not reused as an HTTP tunnel in this iteration.

## Relay-carried dashboards (CGNAT)

A node that cannot accept an inbound connection still offers its dashboard by
keeping one outbound connection to a relay:

```bash
peervps serve --tls --relay-dashboard relay.example.com:7073
# relay pairing: peervps://relay.example.com:7073/pv-1a2b3c4d5e6f7a8b?token=pvps_…&pin=sha256:…
```

* **Registration is the node key.** The node registers `RegisterDashboard` on
  the relay's Noise control channel, exactly like a peer registers for calls.
  The id is derived from the Noise static key (`pv-` + 8 bytes of the public
  key), so only the holder of `node.key` can claim that id, and a reconnect
  replaces the previous registration. The registration is dropped the moment
  the control connection closes, so an unplugged node stops being reachable.
* **Routing preamble.** A client opens a TCP connection to the relay and writes
  exactly one line, `dashboard <node-id>\n`, then goes straight into TLS. The
  relay peeks at those bytes before its Noise path (so peers are unaffected),
  resolves the id, asks the node to dial in with the same token flow peers use,
  and splices the two raw streams. Nothing is written back: the client's first
  TLS byte may already be waiting, and an acknowledgement line would have to be
  drained before the upgrade could start.
* **The relay stays blind.** It splices bytes and nothing else: the TLS session
  runs end to end to the node's own listener, and the client accepts only the
  certificate whose SHA-256 matches the `pin` in the link. A relay can refuse or
  delay a connection; it cannot read the bearer token or forge a response.
* **Client transport.** `ConnectionSettings.relayNode` (the link's path segment,
  which requires a `pin`) makes `ApiClient` set `HttpClient.connectionFactory`,
  whose task writes the preamble and then applies `SecureSocket.secure` with a
  `SecurityContext` that has no trusted roots. Because the factory returns the
  already-secured socket, `HttpClient` speaks HTTP/1.1 and SSE over it unchanged
  — no second TLS layer, and the pin is still the only trust anchor.
* **Node forwarding.** Each spliced client is proxied to the node's own loopback
  HTTPS listener, so certificates, routes and middleware are identical to a
  direct connection; `--relay-dashboard` therefore requires `--tls`.

## Platform matrix

The node is always the source of truth; capabilities describe which controls a
build shows, not which operations exist.

| Area | Desktop (macOS first, Windows/Linux) | Mobile (iOS/Android) |
|---|---|---|
| Host telemetry, allocation sliders | yes | hidden |
| Guest images (pull / import from node disk) | yes | hidden |
| Console: offers, deploy, scale-to-zero, terminate | yes | yes |
| Serial terminal (xterm, keyboard input) | yes | yes |
| Access info (SSH, RDP, VNC) | yes, VNC opens locally | copy only |
| Wallet: balance, journal, top-up | yes | yes |
| Peers: invite, add, approve, remove, UPnP, relay | yes | read-only list |
| Failover topology | view + kill/restore | hidden (renter tab set) |

`lib/core/caps.dart` is the single switch (`Platform.is…` at startup); tests
inject `AppCapabilities.desktop`/`.mobile` directly.

## Layout

```
lib/
  app/        PeerVpsApp, shell/navigation, connection screen, AppController
  core/       models, HTTP client, pair parsing, settings, live reducer, format
  views/      host, console (+terminal), wallet, failover, peers
  widgets/    panels, buttons, stats, sparkline, table primitives
```

State is deliberately small: one `AppController` (ChangeNotifier) behind an
`InheritedNotifier`, and one `LiveController` per connection. Views fetch their
own data and subscribe to live state with `LiveBuilder`. No code generation and
no dependency beyond `http`, `crypto`, `xterm`, `shared_preferences`,
`file_selector` and `url_launcher`.

## Verification

* `flutter analyze` — clean.
* `flutter test` — 49 passing: unit tests for format/tail/pairing/models/HTTP
  contract and the live reducer, plus widget tests that drive the real views
  against a fake `NodeApi` (desktop host/console/wallet/failover and the mobile
  tab set).
* `flutter build macos` (debug, and release as an arm64 slice — see the README
  note on Xcode 27's `lipo`), `flutter build apk --debug`, and an iOS build
  without signing.
* Manual end-to-end: `peervps serve --hypervisor qemu` on the Mac, deploy from
  the Flutter console, log in on the serial console, scale to zero, terminate.
  Screenshots of every view against that node are in the pull request.
* Rust: `cargo test --workspace`, `cargo clippy --workspace --all-targets -- -D
  warnings`, `cargo fmt --all --check`. New host routes have a round-trip test
  in `crates/peervps-core/src/host/api.rs`.

## Known limits

* The failover view drives the same two-node demo topology as the Tauri app;
  the failover controller and routing table are real, the peers are simulated.
* Importing an image takes a path **on the node's disk**. It is a host action;
  mobile hides it.
* `POST /v1/account/top-up` is the simulated gateway (signed webhook verifier),
  matching the Tauri command. A real payment provider is out of scope.
* Opening a VNC screen only makes sense when the node is local; remote nodes show
  the address to copy, because the display port lives on the node's loopback.
