import 'package:flutter/widgets.dart';

import '../core/api.dart';
import '../core/caps.dart';
import '../core/live.dart';
import '../core/models.dart';
import '../core/pair.dart';
import '../core/settings.dart';

/// Owns the connection to one node: settings, the API client, live state and
/// the last health probe. Views read it through [AppScope].
class AppController extends ChangeNotifier {
  final AppCapabilities caps;
  final SettingsStore _store;
  final NodeApi Function(ConnectionSettings settings) _open;

  NodeApi? _api;
  LiveController? _live;
  ConnectionSettings? _settings;
  Health? _health;
  bool _connecting = false;
  String? _error;
  bool _restored = false;

  AppController({
    AppCapabilities? caps,
    SettingsStore? store,
    NodeApi Function(ConnectionSettings settings)? open,
  })  : caps = caps ?? AppCapabilities.forPlatform(),
        _store = store ?? SettingsStore(),
        _open = open ?? ApiClient.new;

  /// A controller that is already connected, for widget tests and previews.
  AppController.preview({
    required NodeApi api,
    required ConnectionSettings settings,
    required Health health,
    this.caps = AppCapabilities.desktop,
  })  : _store = SettingsStore(),
        _open = ApiClient.new,
        _api = api,
        _settings = settings,
        _health = health,
        _restored = true {
    _live = LiveController(api, autoStart: false);
  }

  NodeApi get api => _api!;
  LiveController get live => _live!;
  ConnectionSettings? get settings => _settings;
  Health? get health => _health;
  bool get connecting => _connecting;
  String? get error => _error;
  bool get connected => _api != null && _health != null;

  /// Load the saved connection and try it once.
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    final saved = await _store.load();
    if (saved == null) return;
    _settings = saved;
    await connect(saved, persist: false, silent: true);
  }

  Future<bool> connect(ConnectionSettings settings, {bool persist = true, bool silent = false}) async {
    _connecting = true;
    _error = null;
    if (!silent) notifyListeners();
    final api = _open(settings);
    try {
      final health = await api.health();
      // /v1/health does not authenticate, so prove the token against a protected
      // route before the dashboard claims to be connected: a restarted node
      // mints a new per-run key and the saved one is dead.
      await api.account();
      _live?.dispose();
      _live = LiveController(api)..start();
      _api = api;
      _health = health;
      _settings = settings;
      if (persist) await _store.save(settings);
      _connecting = false;
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      final refused = e.status == 401 || e.code == 'unauthorized';
      _error = refused ? 'pairing expired: this node wants a new key, pair it again' : e.toString();
      // Only the automatic restore can retire a saved pairing: a token typed by
      // hand that fails says nothing about the node someone paired earlier.
      if (refused && !persist) await _store.clear();
      _connecting = false;
      if (!silent) notifyListeners();
      return false;
    } catch (e) {
      _error = '$e';
      _connecting = false;
      if (!silent) notifyListeners();
      return false;
    }
  }

  Future<void> disconnect({bool forget = false}) async {
    _live?.dispose();
    _live = null;
    _api = null;
    _health = null;
    _error = null;
    if (forget) {
      _settings = null;
      await _store.clear();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _live?.dispose();
    super.dispose();
  }
}

class AppScope extends InheritedNotifier<AppController> {
  const AppScope({super.key, required AppController controller, required super.child})
      : super(notifier: controller);

  static AppController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing above this widget');
    return scope!.notifier!;
  }

  /// Read the controller without subscribing; safe from `initState`.
  static AppController read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope is missing above this widget');
    return scope!.notifier!;
  }
}

/// Rebuilds when live node state changes.
class LiveBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, LiveController live) builder;

  const LiveBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    return AnimatedBuilder(animation: controller.live, builder: (context, _) => builder(context, controller.live));
  }
}
