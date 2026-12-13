import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../peers/peers_panel.dart';

/// Renter-facing peer list on phones: read-only trust, live status, offers.
class PeersView extends StatelessWidget {
  const PeersView({super.key});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: PeersPanel(controls: AppScope.of(context).caps.failoverControls),
    );
  }
}
