// 🟣 NIMMY — Flutter Dart Platform Bridge to Kotlin Android Core
// ==============================================================
import 'package:flutter/services.dart';

class NimmyNativeBridge {
  static const MethodChannel _channel = MethodChannel('ai.nimmy.nimmy/bridge');

  /// Speak through Android's visible system TTS engine. The call is best
  /// effort; the text response remains the source of truth if TTS is absent.
  static Future<bool> speak(
    String text, {
    String localeId = 'en-IN',
    double volume = 0.85,
  }) async {
    try {
      final result = await _channel.invokeMethod<bool>('speak', {
        'text': text,
        'localeId': localeId,
        'volume': volume.clamp(0.0, 1.0),
      });
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> setReminderAlertsEnabled(bool enabled) async {
    try {
      return await _channel.invokeMethod<bool>('setReminderAlertsEnabled', {
            'enabled': enabled,
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> stopSpeaking() async {
    try {
      final result = await _channel.invokeMethod<bool>('stopSpeaking');
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Deferred until the visible, user-started recording milestone.
  static Future<bool> startBackgroundService() async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'startBackgroundService',
      );
      return result ?? false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Deferred until the visible, user-started recording milestone.
  static Future<bool> stopBackgroundService() async {
    try {
      final result = await _channel.invokeMethod<bool>('stopBackgroundService');
      return result ?? false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Check the deferred recording service status.
  static Future<bool> isServiceRunning() async {
    try {
      final result = await _channel.invokeMethod<bool>('isServiceRunning');
      return result ?? false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Deferred until visible foreground recording is implemented.
  static Future<Map<String, dynamic>> startVoiceRecording() async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'startVoiceRecording',
      );
      return result ?? {'status': 'unavailable', 'filePath': null};
    } on PlatformException catch (e) {
      return {'status': 'error', 'message': e.message};
    } catch (e) {
      return {'status': 'error', 'message': e.toString()};
    }
  }

  /// Deferred until visible foreground recording is implemented.
  static Future<Map<String, dynamic>> stopVoiceRecording() async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'stopVoiceRecording',
      );
      return result ??
          {'status': 'unavailable', 'filePath': null, 'fileSizeBytes': 0};
    } on PlatformException catch (e) {
      return {'status': 'error', 'message': e.message};
    } catch (e) {
      return {'status': 'error', 'message': e.toString()};
    }
  }

  /// Bind one owner lease before native scheduling. No permission is requested.
  /// A missing platform is distinct from an Android ownership/persistence error.
  static Future<String?> activateReminderOwner(String ownerId) async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'activateReminderOwner',
        {'ownerId': ownerId},
      );
      final epoch = result?['epoch'];
      if (result?['active'] != true || epoch is! String || epoch.isEmpty) {
        throw StateError('Android reminder ownership was not confirmed.');
      }
      return epoch;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<bool> deactivateReminderOwner({
    required String ownerId,
    required String epoch,
  }) async {
    try {
      return await _channel.invokeMethod<bool>('deactivateReminderOwner', {
            'ownerId': ownerId,
            'epoch': epoch,
          }) ==
          true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Schedule an inexact, user-confirmed Android alarm for this owner lease.
  /// Restoration is restricted natively to an already accepted matching time.
  static Future<Map<String, dynamic>> scheduleAlarm({
    required String ownerId,
    required String epoch,
    required String reminderId,
    required String title,
    required String body,
    required DateTime scheduledTime,
    bool restoreOnly = false,
  }) async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        restoreOnly ? 'restoreReminderAlarm' : 'scheduleAlarm',
        {
          'ownerId': ownerId,
          'epoch': epoch,
          'reminderId': reminderId,
          'title': title,
          'body': body,
          'triggerAtMillis': scheduledTime.millisecondsSinceEpoch,
        },
      );
      return result ?? {'scheduled': false};
    } on PlatformException {
      return {'scheduled': false, 'reason': 'native_unavailable'};
    } on MissingPluginException {
      return {'scheduled': false, 'reason': 'native_unavailable'};
    }
  }

  static Future<bool> cancelAlarm({
    required String ownerId,
    required String epoch,
    required String reminderId,
  }) async {
    try {
      final result = await _channel.invokeMethod<bool>('cancelAlarm', {
        'ownerId': ownerId,
        'epoch': epoch,
        'reminderId': reminderId,
      });
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Retrieve device hardware telemetry when the Android bridge is available.
  static Future<Map<String, dynamic>> getDeviceInfo() async {
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'getDeviceInfo',
      );
      return result ??
          {'available': false, 'error': 'NATIVE_BRIDGE_UNAVAILABLE'};
    } on PlatformException {
      return {'available': false, 'error': 'NATIVE_BRIDGE_UNAVAILABLE'};
    } catch (_) {
      return {'available': false, 'error': 'NATIVE_BRIDGE_UNAVAILABLE'};
    }
  }

  /// Launch external application by package name
  static Future<bool> launchApp(String packageName) async {
    try {
      final result = await _channel.invokeMethod<bool>('launchApp', {
        'packageName': packageName,
      });
      return result ?? false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Check runtime audio and notification permissions
  static Future<Map<String, bool>> checkPermissions() async {
    try {
      final result = await _channel.invokeMapMethod<String, bool>(
        'checkPermissions',
      );
      return result ?? {'recordAudio': false, 'notifications': false};
    } on PlatformException {
      return {'recordAudio': false, 'notifications': false};
    } catch (_) {
      return {'recordAudio': false, 'notifications': false};
    }
  }

  static Future<bool> canDrawOverlays() async {
    try {
      final result = await _channel.invokeMethod<bool>('canDrawOverlays');
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestOverlayPermission() async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'requestOverlayPermission',
      );
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> startFloatingBubbleOverlay({
    String theme = 'magicBlue',
    String hat = 'auto',
    String style = 'purpleModel',
  }) async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'startFloatingBubbleOverlay',
        {'theme': theme, 'hat': hat, 'style': style},
      );
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> stopFloatingBubbleOverlay() async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'stopFloatingBubbleOverlay',
      );
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isFloatingBubbleRunning() async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'isFloatingBubbleRunning',
      );
      return result ?? false;
    } catch (_) {
      return false;
    }
  }
}
