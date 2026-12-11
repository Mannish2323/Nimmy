import '../../core/native/nimmy_bridge.dart';
import '../../models/reminder.dart';
import '../storage/nimmy_repository.dart';

abstract interface class ReminderScheduler {
  String get timezone;

  Future<void> initialize();

  Future<bool> schedule(NimmyReminder reminder);

  Future<void> cancel(String reminderId);
}

abstract interface class OwnerReminderSession {
  bool get isClosed;
  Future<void> closeOwnerSession();
}

class NativeReminderScheduler
    implements ReminderScheduler, OwnerReminderSession {
  NativeReminderScheduler({
    required this.ownerId,
    required NimmyRepository repository,
    this.configuredTimezone = 'UTC',
    this.alertsEnabled,
    this.ownerActive,
    this.onOwnerBound,
    DateTime Function()? clock,
  }) : _repository = repository,
       _clock = clock ?? DateTime.now;

  final String ownerId;
  final NimmyRepository _repository;
  final bool Function()? alertsEnabled;
  final bool Function()? ownerActive;
  final void Function()? onOwnerBound;
  final DateTime Function() _clock;
  final String configuredTimezone;
  Future<void>? _initialization;
  Future<void>? _closing;
  String? _epoch;
  bool _closed = false;
  String? startupWarning;

  @override
  bool get isClosed => _closed;

  bool get _ownerCurrent => !_closed && (ownerActive?.call() ?? true);

  @override
  String get timezone => configuredTimezone;

  @override
  Future<void> initialize() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    if (!_ownerCurrent) {
      throw StateError('The reminder owner session is closed.');
    }
    try {
      _epoch = await NimmyNativeBridge.activateReminderOwner(ownerId);
      if (!_ownerCurrent) {
        throw StateError('The owner changed during reminder initialization.');
      }
      // Publish the revocation hook before any restoration awaits. An auth
      // transition during reconciliation must already know this exact lease.
      onOwnerBound?.call();
      if (!_ownerCurrent) {
        throw StateError('The owner changed during reminder initialization.');
      }
      final available = _epoch != null;
      final alertsSynced =
          available &&
          await NimmyNativeBridge.setReminderAlertsEnabled(
            alertsEnabled?.call() ?? true,
          );
      if (!_ownerCurrent) {
        throw StateError('The owner changed during reminder initialization.');
      }
      var unconfirmed = 0;
      final reminders = await _repository.listReminders();
      for (final reminder in reminders) {
        if (!_ownerCurrent) {
          throw StateError('The owner changed during reminder reconciliation.');
        }
        if (reminder.userId != ownerId || !reminder.notificationScheduled) {
          continue;
        }
        var accepted = false;
        if (available &&
            alertsSynced &&
            alertsEnabled?.call() != false &&
            reminder.status == ReminderStatus.pending &&
            reminder.scheduledAt.isAfter(_clock().toUtc())) {
          final result = await NimmyNativeBridge.scheduleAlarm(
            ownerId: ownerId,
            epoch: _epoch!,
            reminderId: reminder.id,
            title: 'Nimmy reminder',
            body: reminder.title,
            scheduledTime: reminder.scheduledAt,
            restoreOnly: true,
          );
          accepted = result['scheduled'] == true;
        }
        if (!_ownerCurrent) {
          throw StateError('The owner changed during reminder reconciliation.');
        }
        if (!accepted) {
          unconfirmed++;
          await _repository.saveReminder(
            reminder.copyWith(
              notificationScheduled: false,
              updatedAt: _clock().toUtc(),
            ),
          );
        }
      }
      if (!available) {
        startupWarning =
            'Android reminder scheduling is unavailable on this platform.';
      } else if (!alertsSynced || unconfirmed > 0) {
        startupWarning = 'Some reminder schedules need review. Legacy, past, disabled or unconfirmed alarms were not restored. Open Reminders to reschedule them.';
      }
    } catch (_) {
      await closeOwnerSession();
      rethrow;
    }
  }

  @override
  Future<bool> schedule(NimmyReminder reminder) async {
    final epoch = _epoch;
    if (!_ownerCurrent ||
        epoch == null ||
        reminder.userId != ownerId ||
        reminder.status != ReminderStatus.pending ||
        alertsEnabled?.call() == false ||
        !reminder.scheduledAt.isAfter(_clock().toUtc())) {
      return false;
    }
    final result = await NimmyNativeBridge.scheduleAlarm(
      ownerId: ownerId,
      epoch: epoch,
      reminderId: reminder.id,
      title: 'Nimmy reminder',
      body: reminder.title,
      scheduledTime: reminder.scheduledAt,
    );
    return _ownerCurrent && _epoch == epoch && result['scheduled'] == true;
  }

  @override
  Future<void> cancel(String reminderId) async {
    final epoch = _epoch;
    if (!_ownerCurrent || epoch == null) {
      throw StateError('The reminder owner session is closed.');
    }
    final canceled = await NimmyNativeBridge.cancelAlarm(
      ownerId: ownerId,
      epoch: epoch,
      reminderId: reminderId,
    );
    if (!canceled) {
      throw StateError('Android alarm cancellation was not confirmed.');
    }
  }

  @override
  Future<void> closeOwnerSession() {
    _closed = true;
    return _closing ??= _close().whenComplete(() {
      _closing = null;
    });
  }

  Future<void> _close() async {
    final epoch = _epoch;
    if (epoch == null) return;
    final revoked = await NimmyNativeBridge.deactivateReminderOwner(
      ownerId: ownerId,
      epoch: epoch,
    );
    if (!revoked) {
      throw StateError('Android reminder owner cleanup was not confirmed.');
    }
    _epoch = null;
  }
}

class NoopReminderScheduler implements ReminderScheduler {
  @override
  String get timezone => 'UTC';

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> schedule(NimmyReminder reminder) async => false;

  @override
  Future<void> cancel(String reminderId) async {}
}
