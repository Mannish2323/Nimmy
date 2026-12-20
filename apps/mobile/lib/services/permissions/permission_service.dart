import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';

/// All permissions Nimmy may request.
/// Each is requested at runtime only when the specific feature is first used.
/// Never requested on cold launch.
enum NimmyPermission {
  microphone,
  notifications,

  /// Photos / gallery — Android 13+ uses READ_MEDIA_IMAGES
  photos,

  /// Videos — Android 13+ uses READ_MEDIA_VIDEO
  videos,

  /// Audio files — Android 13+ uses READ_MEDIA_AUDIO
  audio,

  /// Legacy external storage read (Android ≤12)
  storage,
}

enum NimmyPermissionStatus { allowed, denied, restricted, permanentlyDenied }

class PermissionService {
  /// Cached Android SDK version — resolved once per session.
  static int? _androidSdkVersion;

  static Future<int> _sdkVersion() async {
    if (_androidSdkVersion != null) return _androidSdkVersion!;
    if (!Platform.isAndroid) return 0;
    final info = await DeviceInfoPlugin().androidInfo;
    _androidSdkVersion = info.version.sdkInt;
    return _androidSdkVersion!;
  }

  Future<NimmyPermissionStatus> status(NimmyPermission permission) async {
    final perms = await _resolve(permission);
    if (perms.isEmpty) return NimmyPermissionStatus.allowed;
    // Reading the permission center must never trigger an Android prompt.
    // Only request() below is allowed to ask the user for access.
    final statuses = await Future.wait(perms.map((p) => p.status));
    return _mapAll(statuses);
  }

  /// Request the permission from the user.
  /// Only called at the moment the feature needs it, never on app start.
  Future<NimmyPermissionStatus> request(NimmyPermission permission) async {
    final perms = await _resolve(permission);
    if (perms.isEmpty) return NimmyPermissionStatus.allowed;
    final Map<Permission, PermissionStatus> results = {};
    for (final p in perms) {
      final current = await p.status;
      results[p] = current.isGranted ? current : await p.request();
    }
    return _mapAll(results.values);
  }

  Future<bool> openSettings() => openAppSettings();

  /// Returns the correct platform permission(s) for a given [NimmyPermission].
  /// Adapts automatically to Android API level.
  Future<List<Permission>> _resolve(NimmyPermission permission) async {
    switch (permission) {
      case NimmyPermission.microphone:
        return [Permission.microphone];
      case NimmyPermission.notifications:
        return [Permission.notification];
      case NimmyPermission.photos:
        if (Platform.isAndroid) {
          final sdk = await _sdkVersion();
          return sdk >= 33
              ? [Permission.photos] // READ_MEDIA_IMAGES
              : [Permission.storage]; // READ_EXTERNAL_STORAGE ≤API32
        }
        return [Permission.photos];
      case NimmyPermission.videos:
        if (Platform.isAndroid) {
          final sdk = await _sdkVersion();
          return sdk >= 33
              ? [Permission.videos] // READ_MEDIA_VIDEO
              : [Permission.storage];
        }
        return [Permission.videos];
      case NimmyPermission.audio:
        if (Platform.isAndroid) {
          final sdk = await _sdkVersion();
          return sdk >= 33
              ? [Permission.audio] // READ_MEDIA_AUDIO
              : [Permission.storage];
        }
        return [Permission.audio];
      case NimmyPermission.storage:
        if (Platform.isAndroid) {
          final sdk = await _sdkVersion();
          if (sdk >= 33) {
            // On API 33+ READ_EXTERNAL_STORAGE is deprecated; return granular set
            return [Permission.photos, Permission.videos, Permission.audio];
          }
          return [Permission.storage];
        }
        return [];
    }
  }

  NimmyPermissionStatus _mapAll(Iterable<PermissionStatus> statuses) {
    NimmyPermissionStatus worst = NimmyPermissionStatus.allowed;
    for (final s in statuses) {
      final mapped = _map(s);
      if (mapped == NimmyPermissionStatus.permanentlyDenied) return mapped;
      if (mapped == NimmyPermissionStatus.restricted) worst = mapped;
      if (mapped == NimmyPermissionStatus.denied &&
          worst != NimmyPermissionStatus.restricted) {
        worst = mapped;
      }
    }
    return worst;
  }

  NimmyPermissionStatus _map(PermissionStatus status) {
    if (status.isGranted || status.isLimited || status.isProvisional) {
      return NimmyPermissionStatus.allowed;
    }
    if (status.isPermanentlyDenied) {
      return NimmyPermissionStatus.permanentlyDenied;
    }
    if (status.isRestricted) return NimmyPermissionStatus.restricted;
    return NimmyPermissionStatus.denied;
  }
}
