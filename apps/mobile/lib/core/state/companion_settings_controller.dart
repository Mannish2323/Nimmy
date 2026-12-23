import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../models/companion_config.dart';
import '../native/nimmy_bridge.dart';

abstract class CompanionConfigStore {
  Future<String?> readRaw();
  Future<void> writeRaw(String value);
}

class HiveCompanionConfigStore implements CompanionConfigStore {
  static const _boxName = 'nimmy_companion_settings';
  static const _key = 'config_v1';

  @override
  Future<String?> readRaw() async {
    final box = await Hive.openBox<String>(_boxName);
    return box.get(_key);
  }

  @override
  Future<void> writeRaw(String value) async {
    final box = await Hive.openBox<String>(_boxName);
    await box.put(_key, value);
  }
}

class InMemoryCompanionConfigStore implements CompanionConfigStore {
  String? _data;

  @override
  Future<String?> readRaw() async => _data;

  @override
  Future<void> writeRaw(String value) async {
    _data = value;
  }
}

/// Manages real persisted Bubble Studio & 10-category Companion Settings,
/// plus Android SYSTEM_ALERT_WINDOW overlay bridge state.
class CompanionSettingsController extends ChangeNotifier {
  CompanionSettingsController({
    CompanionConfigStore? store,
    Stream<bool>? powerMode,
    this.allowBatterySaver = true,
  })
    : _powerMode = powerMode,
      _store = store ?? HiveCompanionConfigStore();

  final CompanionConfigStore _store;

  /// Personal debug APK can stay at full animation performance.
  final bool allowBatterySaver;

  NimmyCompanionConfig _effective(NimmyCompanionConfig value) => allowBatterySaver
      ? value
      : value.copyWith(autoBatterySaver: false, batterySaverAnimation: false);

  NimmyCompanionConfig _config = const NimmyCompanionConfig();
  bool _overlayPermissionGranted = false;
  bool _systemOverlayRunning = false;
  String? _overlayError;
  String? _settingsError;

  static const _power = EventChannel('ai.nimmy.nimmy/power');
  final Stream<bool>? _powerMode;
  StreamSubscription<bool>? _subscription;
  bool? _systemSaver;
  bool? get systemSaver => _systemSaver;

  // The Android value is transient. Only the user's mode belongs in Hive.
  NimmyCompanionConfig get config => !allowBatterySaver
      ? _effective(_config)
      : _config.autoBatterySaver
          ? _config.copyWith(batterySaverAnimation: _systemSaver == true)
          : _config;

  void _syncPowerMode() {
    if (!allowBatterySaver || !_config.autoBatterySaver) {
      unawaited(_subscription?.cancel());
      _subscription = null;
      _systemSaver = null;
      return;
    }
    if (_subscription != null) return;
    final stream = _powerMode ?? _power.receiveBroadcastStream().cast<bool>();
    _subscription = stream.listen((value) {
      if (_systemSaver == value) return;
      _systemSaver = value;
      notifyListeners();
    }, onError: (Object _) {
      _systemSaver = null;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  bool get overlayPermissionGranted => _overlayPermissionGranted;
  bool get systemOverlayRunning => _systemOverlayRunning;
  String? get overlayError => _overlayError;
  String? get settingsError => _settingsError;

  Future<void> initialize() async {
    try {
      final raw = await _store.readRaw();
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          _config = NimmyCompanionConfig.fromJson(decoded);
        }
      }
    } catch (_) {
      _config = const NimmyCompanionConfig();
    }
    _syncPowerMode();
    await refreshSystemOverlayStatus();
    notifyListeners();
  }

  Future<void> refreshSystemOverlayStatus() async {
    _overlayPermissionGranted = await NimmyNativeBridge.canDrawOverlays();
    _systemOverlayRunning = await NimmyNativeBridge.isFloatingBubbleRunning();
    notifyListeners();
  }

  Future<void> update(NimmyCompanionConfig next) async {
    next = _effective(next);
    _settingsError = null;
    if (next.reminderAlertsEnabled != _config.reminderAlertsEnabled) {
      final accepted = await NimmyNativeBridge.setReminderAlertsEnabled(
        next.reminderAlertsEnabled,
      );
      if (!accepted) {
        _settingsError =
            'Android did not accept the reminder notification setting.';
        notifyListeners();
        return;
      }
    }
    _config = next;
    _syncPowerMode();
    _overlayError = null;
    notifyListeners();
    try {
      await _store.writeRaw(jsonEncode(next.toJson()));
    } catch (_) {
      _settingsError =
          'This setting could not be saved and may reset after restart.';
      notifyListeners();
    }
    if (_systemOverlayRunning) {
      await NimmyNativeBridge.startFloatingBubbleOverlay(
        theme: next.theme.name,
        hat: next.hat.name,
        style: next.orbStyle.name,
      );
    }
  }

  Future<void> resetDefaults() async {
    await stopSystemOverlay();
    await update(const NimmyCompanionConfig());
  }

  Future<bool> toggleSystemOverlay(bool enable) async {
    _overlayError = null;
    if (!enable) {
      await stopSystemOverlay();
      return true;
    }

    final permitted = await NimmyNativeBridge.canDrawOverlays();
    _overlayPermissionGranted = permitted;
    if (!permitted) {
      _overlayError =
          'Enable "Display over other apps" in Android settings, then retry.';
      await NimmyNativeBridge.requestOverlayPermission();
      await update(_config.copyWith(systemOverlayEnabled: false));
      return false;
    }

    final started = await NimmyNativeBridge.startFloatingBubbleOverlay(
      theme: _config.theme.name,
      hat: _config.hat.name,
      style: _config.orbStyle.name,
    );
    _systemOverlayRunning = started;
    if (!started) {
      _overlayError = 'Could not start Android floating overlay service.';
    }
    await update(_config.copyWith(systemOverlayEnabled: started));
    return started;
  }

  Future<void> stopSystemOverlay() async {
    await NimmyNativeBridge.stopFloatingBubbleOverlay();
    _systemOverlayRunning = false;
    await update(_config.copyWith(systemOverlayEnabled: false));
  }
}
