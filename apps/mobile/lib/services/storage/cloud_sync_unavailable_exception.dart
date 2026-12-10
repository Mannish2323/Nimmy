/// Raised before any merge, upload, or cloud-backed mutation is attempted.
///
/// Callers must keep using the local repository and must not report that data
/// has been synchronized. This is a deliberate safety gate, not a network
/// failure that retrying can resolve.
class CloudSyncUnavailableException implements Exception {
  const CloudSyncUnavailableException();

  static const message =
      'Cloud sync is paused to protect your saved data. '
      'Nimmy will keep using local storage.';

  @override
  String toString() => message;
}
