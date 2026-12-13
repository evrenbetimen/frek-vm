/// What this build can do, independent of which node it is connected to.
///
/// The node is always the source of truth: hosting a VM, shaping the host
/// allocation, importing images and killing peers are things the *node* does.
/// Desktop builds expose those controls; phone builds are renter clients and
/// hide them. The remote host's telemetry stays readable on desktop because
/// that is where a provider watches the machine.
library;

import 'dart:io' show Platform;

class AppCapabilities {
  /// Host dashboard (allocation, telemetry, guests, local images).
  final bool host;

  /// Kill/restore the simulated failover peers.
  final bool failoverControls;

  /// Import a file that lives on the node's own disk (needs a real file picker).
  final bool imageImport;

  /// Open a guest's VNC screen in a local viewer.
  final bool openScreen;

  const AppCapabilities({
    required this.host,
    required this.failoverControls,
    required this.imageImport,
    required this.openScreen,
  });

  static const desktop =
      AppCapabilities(host: true, failoverControls: true, imageImport: true, openScreen: true);

  static const mobile =
      AppCapabilities(host: false, failoverControls: false, imageImport: false, openScreen: false);

  static AppCapabilities forPlatform() {
    if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) return desktop;
    return mobile;
  }
}
