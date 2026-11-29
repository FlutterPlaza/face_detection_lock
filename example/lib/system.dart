import 'package:face_detection_lock/face_detection_lock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Face templates, persisted encrypted on the device.
final faceProvider = LocalFaceVerificationProvider(
  store: SecureTemplateStore(),
);

/// Native lock services (app lock, guard mode, device admin).
class LockSystem {
  static const _channel = MethodChannel('face_lock/system');

  static Future<SystemStatus> status() async {
    final m = await _channel.invokeMapMethod<String, dynamic>('getStatus');
    return SystemStatus.fromMap(m ?? const {});
  }

  static Future<void> setLockedApps(Iterable<String> apps) =>
      _channel.invokeMethod('setLockedApps', {'apps': apps.toList()});

  static Future<void> setAppLockEnabled(bool enabled) =>
      _channel.invokeMethod('setAppLockEnabled', {'enabled': enabled});

  static Future<void> setHasFace(bool value) =>
      _channel.invokeMethod('setHasFace', {'value': value});

  static Future<void> setHasPin(bool value) =>
      _channel.invokeMethod('setHasPin', {'value': value});

  static Future<void> setGuardSettings(int timeoutSec, bool multi) =>
      _channel.invokeMethod(
          'setGuardSettings', {'timeout': timeoutSec, 'multi': multi});

  static Future<void> openAccessibilitySettings() =>
      _channel.invokeMethod('openAccessibilitySettings');

  static Future<void> openAppInfo() => _channel.invokeMethod('openAppInfo');

  static Future<void> requestAdmin() => _channel.invokeMethod('requestAdmin');

  static Future<void> removeAdmin() => _channel.invokeMethod('removeAdmin');

  /// Returns false if camera permission had to be requested first.
  static Future<bool> startGuard() async =>
      await _channel.invokeMethod<bool>('startGuard') ?? false;

  static Future<void> stopGuard() => _channel.invokeMethod('stopGuard');

  static Future<bool> lockNow() async =>
      await _channel.invokeMethod<bool>('lockNow') ?? false;

  static Future<List<InstalledApp>> installedApps() async {
    final list = await _channel.invokeListMethod<Map>('getInstalledApps');
    return [
      for (final m in list ?? const <Map>[])
        InstalledApp(
          package: m['package'] as String,
          name: m['name'] as String,
          icon: m['icon'] as Uint8List?,
        ),
    ];
  }

  /// Called by the lock screen once the user is verified.
  static Future<void> unlocked(String pkg) =>
      _channel.invokeMethod('unlocked', {'pkg': pkg});

  /// Leaves the lock screen without unlocking.
  static Future<void> goHome() => _channel.invokeMethod('goHome');
}

class SystemStatus {
  const SystemStatus({
    required this.accessibility,
    required this.admin,
    required this.guardRunning,
    required this.appLockEnabled,
    required this.lockedApps,
    required this.guardTimeout,
    required this.guardMulti,
    required this.sdk,
  });

  factory SystemStatus.fromMap(Map<String, dynamic> m) => SystemStatus(
        accessibility: m['accessibility'] == true,
        admin: m['admin'] == true,
        guardRunning: m['guardRunning'] == true,
        appLockEnabled: m['appLockEnabled'] == true,
        lockedApps: {
          ...((m['lockedApps'] as List?) ?? const []).cast<String>()
        },
        guardTimeout: (m['guardTimeout'] as int?) ?? 10,
        guardMulti: m['guardMulti'] != false,
        sdk: (m['sdk'] as int?) ?? 0,
      );

  final bool accessibility;
  final bool admin;
  final bool guardRunning;
  final bool appLockEnabled;
  final Set<String> lockedApps;
  final int guardTimeout;
  final bool guardMulti;
  final int sdk;

  /// Whether the app can lock the whole phone.
  bool get canLockPhone => admin || (accessibility && sdk >= 28);
}

class InstalledApp {
  const InstalledApp({required this.package, required this.name, this.icon});

  final String package;
  final String name;
  final Uint8List? icon;
}

/// Backup PIN, stored encrypted.
class PinStore {
  static const _storage = FlutterSecureStorage();
  static const _key = 'face_lock_backup_pin';

  static Future<bool> hasPin() async =>
      (await _storage.read(key: _key)) != null;

  static Future<bool> check(String pin) async =>
      (await _storage.read(key: _key)) == pin;

  static Future<void> set(String pin) async {
    await _storage.write(key: _key, value: pin);
    await LockSystem.setHasPin(true);
  }

  static Future<void> clear() async {
    await _storage.delete(key: _key);
    await LockSystem.setHasPin(false);
  }
}
