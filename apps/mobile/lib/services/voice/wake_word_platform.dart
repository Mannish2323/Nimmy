import '../../models/wake_word.dart';

abstract interface class WakeWordPlatform {
  Stream<WakeWordEvent> get events;

  Future<WakeWordCapabilities> capabilities();

  Future<WakeWordOperationResult> start({double threshold = 0.50});

  Future<WakeWordOperationResult> stop();

  Future<WakeWordOperationResult> pause({required String reason});

  Future<WakeWordOperationResult> resume();
}

/// Opt-in continuation is a distinct capability. Existing foreground-only
/// implementations and saved choices cannot implicitly request this mode.
abstract interface class HandsFreePlatform {
  Future<WakeWordOperationResult> startHandsFree({required String locale});
  Future<WakeWordOperationResult> continueHandsFree();
}
