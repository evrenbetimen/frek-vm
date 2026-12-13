# Frek VM client (Flutter)

The Frek VM dashboard for macOS, Windows, Linux, iOS and Android. It is a client
for a Frek VM node: the Rust engine (`peervps serve`) owns virtualization,
networking, billing and failover, and the app talks to it over its `/v1` HTTP
API and the `/v1/events` SSE stream.

Desktop builds expose the provider dashboard (host allocation, telemetry, guest
images, failover controls). Phone builds are renter clients: offers, deploy,
scale to zero, terminate, serial console, access info, wallet and peers.

See [docs/design.md](docs/design.md) for the architecture, the Tauri command →
Flutter path map, and the remote-access/pairing security boundary.

## Run it

Start a node on the machine (loopback only):

```bash
cargo run -p peervps-cli -- serve --hypervisor qemu
```

Then run the app:

```bash
cd apps/flutter
flutter run -d macos        # or -d windows / -d linux
```

On first launch the app opens on the pairing screen. For a local node, use
`http://127.0.0.1:7070` and the per-run key `peervps serve` printed on its last
line (a served node has no fixed demo key: the public one is revoked at
startup).

To reach the node from a phone, serve it with TLS and paste the printed pairing
link into the app:

```bash
peervps serve --listen 0.0.0.0:7070 --tls
# pairing: peervps://192.168.1.20:7070?token=pvps_…&pin=sha256:…
```

## Test and build

```bash
flutter analyze
flutter test
flutter build macos
flutter build apk --debug
flutter build ios --no-codesign
```

The widget tests drive the real views against an in-memory `NodeApi`
(`test/support/fake_api.dart`); they never reach the network.

### Universal macOS release builds

Flutter 3.38 and earlier call `lipo <framework> -verify_arch arm64 x86_64` while
unpacking the engine, and Xcode 27's `lipo` rejects more than one architecture
argument on that command, so `flutter build macos --release` fails with
`does not contain architectures "arm64 x86_64"` even though the framework is
universal. Build one slice directly until the Flutter tool is current:

```bash
flutter build macos --release --config-only
xcodebuild -workspace macos/Runner.xcworkspace -scheme Runner \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath build/macos ARCHS=arm64 ONLY_ACTIVE_ARCH=NO build
```

Debug builds and `flutter build apk`/`build ios` are unaffected.
