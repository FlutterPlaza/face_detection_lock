import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// One result from the native face recognition engine.
class EngineFrame {
  EngineFrame.fromMap(Map<dynamic, dynamic> m)
      : faces = (m['faces'] as int?) ?? 0,
        similarity = (m['similarity'] as num?)?.toDouble() ?? 0,
        owner = m['owner'] == true,
        stranger = m['stranger'] == true,
        preview = m['preview'] as Uint8List?,
        enrollProgress = (m['enrollProgress'] as int?) ?? -1,
        enrollTotal = (m['enrollTotal'] as int?) ?? 0,
        enrollDone = m['enrollDone'] as bool?,
        error = m['error'] as String?;

  final int faces;

  /// Best similarity (0..1) between a face in view and the owner.
  final double similarity;

  /// The registered owner is in view.
  final bool owner;

  /// Someone who is not the owner is in view.
  final bool stranger;
  final Uint8List? preview;
  final int enrollProgress;
  final int enrollTotal;

  /// Non-null only on the final enrollment event.
  final bool? enrollDone;
  final String? error;
}

/// Native camera + face recognition (ML Kit detection, FaceNet matching).
class FaceEngine {
  static const _events = EventChannel('face_lock/engine');
  static const _channel = MethodChannel('face_lock/system');

  /// Live results while listened to; the camera runs only while listened.
  static Stream<EngineFrame> frames() => _events
      .receiveBroadcastStream()
      .map((e) => EngineFrame.fromMap(e as Map<dynamic, dynamic>));

  /// Asks for camera permission if needed. Returns true when granted.
  static Future<bool> ensureCamera() async =>
      await _channel.invokeMethod<String>('ensureCamera') == 'granted';

  static Future<bool> hasFace() async =>
      await _channel.invokeMethod<bool>('hasFace') ?? false;

  static Future<void> clearFace() => _channel.invokeMethod('clearFace');

  static Future<void> startEnroll() => _channel.invokeMethod('startEnroll');

  static Future<void> cancelEnroll() => _channel.invokeMethod('cancelEnroll');

  /// Minimum similarity to accept a face as the owner (0.3 lenient – 0.8 strict).
  static Future<void> setThreshold(double value) =>
      _channel.invokeMethod('setThreshold', {'value': value});
}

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

  /// Called by the face screen lock once the owner is verified.
  static Future<void> unlockedDevice() =>
      _channel.invokeMethod('unlocked', {'device': true});

  static Future<void> setFaceScreenLock(bool enabled, bool pickup) =>
      _channel.invokeMethod(
          'setFaceScreenLock', {'enabled': enabled, 'pickup': pickup});

  static Future<void> openSecuritySettings() =>
      _channel.invokeMethod('openSecuritySettings');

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
    required this.hasFace,
    required this.threshold,
    required this.faceScreenLock,
    required this.pickupWake,
    required this.systemLockSecure,
  });

  factory SystemStatus.fromMap(Map<String, dynamic> m) => SystemStatus(
        accessibility: m['accessibility'] == true,
        admin: m['admin'] == true,
        guardRunning: m['guardRunning'] == true,
        appLockEnabled: m['appLockEnabled'] == true,
        lockedApps: {
          ...((m['lockedApps'] as List?) ?? const []).cast<String>()
        },
        guardTimeout: (m['guardTimeout'] as int?) ?? 5,
        guardMulti: m['guardMulti'] != false,
        sdk: (m['sdk'] as int?) ?? 0,
        hasFace: m['hasFace'] == true,
        threshold: (m['threshold'] as num?)?.toDouble() ?? 0.5,
        faceScreenLock: m['faceScreenLock'] == true,
        pickupWake: m['pickupWake'] != false,
        systemLockSecure: m['systemLockSecure'] == true,
      );

  final bool accessibility;
  final bool admin;
  final bool guardRunning;
  final bool appLockEnabled;
  final Set<String> lockedApps;
  final int guardTimeout;
  final bool guardMulti;
  final int sdk;
  final bool hasFace;
  final double threshold;
  final bool faceScreenLock;
  final bool pickupWake;

  /// The phone's own lock screen uses a PIN, pattern or password.
  final bool systemLockSecure;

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
