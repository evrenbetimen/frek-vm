# Quality assurance and quality control

**QA** asks "does the product do what a user expects?" and is answered by scenario tests that drive
the shipped artifacts (real QEMU guests, the `peervps` binary over HTTP, a relay in between).
**QC** asks "is every build fit to merge?" and is answered by gates CI runs on every commit, which
all must pass.

## Test suites

| Suite | Kind | Where | What it proves |
|---|---|---|---|
| Rust unit tests (~90) | QC | `crates/*/src/**` `#[cfg(test)]` | Tunnel codec, Noise handshake, STUN, hole punching, routing, failover detection, hibernation sealing, replication, SLA slashing, ledger/meter/collateral/webhooks, Firecracker backend against a fake API server, interface-name rules, host telemetry probes, allocation, image catalogue and ISO labels, the Windows answer file, a real QEMU booting a Windows-labelled ISO with a password-locked screen, the Noise XX peer channel, two nodes on localhost renting from each other (approval, remote deploy, SSH carried through the channel, scale, terminate), pinned-key and wrong-id refusals, node key and peer list persistence, LAN beacons (and forged ones dropped), UPnP port forwarding against a fake router (port conflicts, permanent-lease routers, CGNAT and double NAT detected, public machines), STUN-confirmed public address, a relay splicing a peer call, a relay carrying a node's dashboard for a client that is not registered, and a dashboard registration expiring when the node disconnects |
| CLI acceptance (3) | QA | `crates/peervps-cli/tests/acceptance.rs` | Starts the real `peervps serve` binary and walks an agent through offers → deploy → status → per-second billing → scale 0/1 → terminate; rejects a bad API key (401), unknown offer and instance (404); on macOS refuses the Firecracker backend with a clear message |
| Flutter unit tests (55) | QC | `apps/flutter/test/**` | Formatting, tail buffers, pairing links (direct, relayed, bad input), models, the HTTP contract against a fake client, the SSE frame decoder and live reducer, the connect flow (a refused token lands on pairing, a wrong manual token keeps a saved pairing), plus widget tests that drive the real views against an in-memory `NodeApi`: desktop host/console/wallet/failover and the mobile renter tab set |
| QEMU backend | QA | `virtualization/qemu/tests.rs`, `qmp.rs`, `seed.rs`, `images.rs` | Command line per accelerator and OS, QMP protocol, cloud-init seed, snapshot framing, image catalogue and checksums; plus a lifecycle test that drives a real QEMU (create → start → pause → snapshot → resume → restore → destroy) wherever QEMU is installed (CI: Linux) |
| Real guest boot | QA (manual, recorded below) | `peervps serve --hypervisor qemu` | Ubuntu 24.04 cloud image boots, cloud-init creates the user, SSH with key and sudo work, the serial console answers, scale to zero and back keeps the session's files |
| Relayed dashboard | QA (manual, recorded below) | `peervps relay` + `serve --tls --relay-dashboard` | The client reaches a node only through the relay: image pull, deploy, serial console, SSH access, scale to zero, terminate |

## CI gates (`.github/workflows/ci.yml`)

Run on every pull request and every push to `main`:

1. `rust` (ubuntu-24.04, with QEMU installed): `cargo fmt --all --check`,
   `cargo clippy --workspace --all-targets --locked -- -D warnings` with `unsafe_code = "deny"`
   workspace-wide (the KVM module is the only audited exception), `cargo test --workspace --locked`
2. `flutter` (ubuntu-24.04): `flutter pub get`, `flutter analyze`, `flutter test`
3. `bundle` (after both, on macOS, Windows and Linux): debug builds of the client for each desktop
   platform plus the Android APK, uploaded as `frek-vm-<platform>` artifacts for manual QA

## Running locally

```bash
cargo fmt --all --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

cd apps/flutter
flutter analyze
flutter test
```

## Real QEMU guest (macOS, Hypervisor.framework, 2026-12-13)

`peervps image pull ubuntu-24.04` (616 MB, SHA-256 verified) → `peervps serve --hypervisor qemu`
→ deploy through the client at 2 vCPU / 4 GiB / 20 GiB:

* the serial console showed the Ubuntu 24.04.5 (aarch64) boot and a login prompt
* SSH with the printed command and root password logged in (`Ubuntu 24.04.5 LTS`, aarch64)
* scale to zero snapshot took 33 s, resume took 2.2 s, terminate removed the VM

## Relayed dashboard (macOS, 2026-12-13)

`peervps relay --listen 127.0.0.1:7073` and `peervps serve --listen 127.0.0.1:7090 --tls
--relay-dashboard 127.0.0.1:7073 --hypervisor qemu`, with the client speaking only the relayed link
`peervps://127.0.0.1:7073/pv-70db4081158381da?token=…&pin=sha256:…`:

* image pull to 100 %, deploy `inst-dc15e70dd9a4` running, serial console `pv-a017a23f login:`
* access `ssh -p 63461 root@127.0.0.1`
* scale to zero (`scaledToZero`) and back (`running`), terminate
* the desktop app showed live telemetry, the guest and the per-second wallet over the relay, with the
  sidebar reading `relay pv-70db4081158381da`
* a Python client opened the relay, sent the routing line, upgraded to TLS itself and got
  `HTTP/1.1 200 OK` for `/v1/health`, proving the splice outside the Dart client

## Two nodes renting from each other (Linux sandbox, software emulation, 2026-10-08)

Node B: `peervps serve --listen 127.0.0.1:7170 --peer-listen 127.0.0.1:7171 --hypervisor qemu` with a CirrOS
0.6.2 disk imported as `cirros`. Node A: `peervps serve --listen 127.0.0.1:7080 --peer-listen 127.0.0.1:7081`
(mock hypervisor, so nothing can run on A itself).

* `peervps --api A peer add pv-…@127.0.0.1:7171` → `waitingForApproval`; B listed A as `pending` with its dial-back address
* `peervps --api B peer approve <A>` → A listed `pv-…/this-machine` among its offers within one refresh
* both nodes restarted: the keys and peer lists were reloaded and the peers came back `online` without re-approval
* `peervps --api A deploy pv-…/this-machine --image cirros` → QEMU started on B; `peervps --api A access` gave
  `ssh -p <local port> …@127.0.0.1` on A
* through that port: the guest's `SSH-2.0-dropbear` banner, then `ssh cirros@127.0.0.1 -p <port>` logged in and
  ran `uname` (`Linux 5.15.0-71-generic`, `QEMU TCG CPU`)
* `peervps --api A terminate` stopped QEMU on B; B's ledger showed the `peer-<A>` account with its welcome credit
* two nodes started on `0.0.0.0` each listed the other under `nearby` within one beacon interval; `--upnp` without a router reported `noGateway` with the port to forward by hand

## Not covered yet

* Hardware-accelerated runs (KVM / Hypervisor.framework / WHPX): the sandbox and CI runners have no nested virtualization, so these use software emulation. QEMU on Windows is not installed in CI, so the Windows lifecycle test skips.
* Firecracker on real `/dev/kvm`; it is tested against a fake API server.
* TUN device creation (needs root / `CAP_NET_ADMIN`).
* UPnP against real routers: tested against a fake gateway only. Relays have been tested on localhost only; a relay on a public VPS with two CGNAT machines is the real-world check still to do.
* The Flutter `integration_test/node_e2e_test.dart` needs a running node and a device; the manual runs above are the live evidence.
* Visual regression baselines and load/performance testing of the event stream.
