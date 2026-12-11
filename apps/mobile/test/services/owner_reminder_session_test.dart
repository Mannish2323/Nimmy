import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/models/reminder.dart';
import 'package:nimmy/services/notifications/notification_service.dart';
import 'package:nimmy/services/storage/in_memory_nimmy_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('ai.nimmy.nimmy/bridge');
  const ownerId = 'owner-a';
  const epoch = 'fixture-epoch';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late DateTime now;
  late InMemoryNimmyRepository repository;
  late List<MethodCall> calls;

  Object? nativeReply(MethodCall call) => switch (call.method) {
    'activateReminderOwner' => {'active': true, 'epoch': epoch},
    'setReminderAlertsEnabled' => true,
    'scheduleAlarm' || 'restoreReminderAlarm' => {'scheduled': true},
    'cancelAlarm' || 'deactivateReminderOwner' => true,
    _ => throw StateError('Unexpected native call: ${call.method}'),
  };

  void mockNative({Future<Object?> Function(MethodCall call)? respond}) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return respond == null ? nativeReply(call) : await respond(call);
    });
  }

  NativeReminderScheduler scheduler({
    bool Function()? alertsEnabled,
    bool Function()? ownerActive,
    void Function()? onOwnerBound,
  }) => NativeReminderScheduler(
    ownerId: ownerId,
    repository: repository,
    alertsEnabled: alertsEnabled,
    ownerActive: ownerActive,
    onOwnerBound: onOwnerBound,
    clock: () => now,
  );

  NimmyReminder reminder({
    String id = 'future-reminder',
    String userId = ownerId,
    DateTime? scheduledAt,
    ReminderStatus status = ReminderStatus.pending,
    bool notificationScheduled = false,
  }) => NimmyReminder(
    id: id,
    userId: userId,
    requestId: 'request-$id',
    title: 'Review $id',
    scheduledAt: scheduledAt ?? now.add(const Duration(hours: 2)),
    timezone: 'UTC',
    source: InteractionSource.text,
    status: status,
    createdAt: now.subtract(const Duration(days: 1)),
    updatedAt: now.subtract(const Duration(hours: 1)),
    notificationScheduled: notificationScheduled,
  );

  Future<NimmyReminder> saved(String id) async =>
      (await repository.listReminders()).singleWhere((value) => value.id == id);

  setUp(() async {
    now = DateTime.utc(2026, 12, 11, 12);
    repository = InMemoryNimmyRepository();
    await repository.initialize();
    calls = [];
    mockNative();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    expect(
      calls.where((call) => call.method.startsWith('request')),
      isEmpty,
      reason: 'Owner binding and reconciliation never request permissions.',
    );
  });

  test('binds once and sends owner, epoch and reminder identity', () async {
    final bridge = scheduler();
    final first = bridge.initialize();
    final second = bridge.initialize();
    expect(identical(first, second), true);
    await first;
    expect(calls.map((call) => call.method), [
      'activateReminderOwner',
      'setReminderAlertsEnabled',
    ]);
    expect(calls.first.arguments, {'ownerId': ownerId});
    expect(calls.last.arguments, {'enabled': true});
    expect(bridge.startupWarning, isNull);

    final value = reminder();
    expect(await bridge.schedule(value), true);
    expect(calls.last.method, 'scheduleAlarm');
    expect(calls.last.arguments, {
      'ownerId': ownerId,
      'epoch': epoch,
      'reminderId': value.id,
      'title': 'Nimmy reminder',
      'body': value.title,
      'triggerAtMillis': value.scheduledAt.millisecondsSinceEpoch,
    });
    await bridge.cancel(value.id);
    expect(calls.last.method, 'cancelAlarm');
    expect(calls.last.arguments, {
      'ownerId': ownerId,
      'epoch': epoch,
      'reminderId': value.id,
    });
    expect(
      calls.where((call) => call.method == 'restoreReminderAlarm'),
      isEmpty,
    );
  });

  test('unbound scheduler cannot schedule or cancel', () async {
    final bridge = scheduler();
    expect(await bridge.schedule(reminder()), false);
    await expectLater(bridge.cancel('future-reminder'), throwsStateError);
    expect(calls, isEmpty);
  });

  test(
    'owner-bound callback runs before settings sync or restoration',
    () async {
      final value = reminder(notificationScheduled: true);
      await repository.saveReminder(value);
      var callbackCount = 0;
      final bridge = scheduler(
        onOwnerBound: () {
          callbackCount++;
          expect(calls.map((call) => call.method), ['activateReminderOwner']);
          expect(calls.single.arguments, {'ownerId': ownerId});
        },
      );
      await bridge.initialize();
      await bridge.initialize();
      expect(callbackCount, 1);
      expect(calls.map((call) => call.method), [
        'activateReminderOwner',
        'setReminderAlertsEnabled',
        'restoreReminderAlarm',
      ]);
      expect((await saved(value.id)).toJson(), value.toJson());
    },
  );

  test(
    'owner-bound callback failure revokes the exact lease before restore',
    () async {
      final value = reminder(notificationScheduled: true);
      await repository.saveReminder(value);
      final failure = StateError('Fixture cleanup registration failed');
      final bridge = scheduler(onOwnerBound: () => throw failure);
      await expectLater(bridge.initialize(), throwsA(same(failure)));
      expect(bridge.isClosed, true);
      expect(calls.map((call) => call.method), [
        'activateReminderOwner',
        'deactivateReminderOwner',
      ]);
      expect(calls.last.arguments, {'ownerId': ownerId, 'epoch': epoch});
      expect((await saved(value.id)).toJson(), value.toJson());
      expect(await bridge.schedule(value), false);
    },
  );

  test(
    'rejects other owners, past, nonpending and disabled reminders',
    () async {
      var enabled = true;
      var active = true;
      final bridge = scheduler(
        alertsEnabled: () => enabled,
        ownerActive: () => active,
      );
      await bridge.initialize();
      calls.clear();
      for (final value in [
        reminder(userId: 'owner-b'),
        reminder(scheduledAt: now.subtract(const Duration(seconds: 1))),
        reminder(scheduledAt: now),
        reminder(status: ReminderStatus.cancelled),
        reminder(status: ReminderStatus.completed),
        reminder(status: ReminderStatus.triggered),
      ]) {
        expect(await bridge.schedule(value), false);
      }
      enabled = false;
      expect(await bridge.schedule(reminder()), false);
      enabled = true;
      active = false;
      expect(await bridge.schedule(reminder()), false);
      expect(calls, isEmpty);
    },
  );

  test(
    'startup restores only accepted future pending records for this owner',
    () async {
      final accepted = reminder(id: 'accepted', notificationScheduled: true);
      final unscheduled = reminder(id: 'unscheduled');
      final otherOwner = reminder(
        id: 'other-owner',
        userId: 'owner-b',
        notificationScheduled: true,
      );
      final rejected = [
        reminder(
          id: 'past',
          scheduledAt: now.subtract(const Duration(minutes: 1)),
          notificationScheduled: true,
        ),
        reminder(id: 'due-now', scheduledAt: now, notificationScheduled: true),
        reminder(
          id: 'cancelled',
          status: ReminderStatus.cancelled,
          notificationScheduled: true,
        ),
        reminder(
          id: 'completed',
          status: ReminderStatus.completed,
          notificationScheduled: true,
        ),
        reminder(
          id: 'triggered',
          status: ReminderStatus.triggered,
          notificationScheduled: true,
        ),
      ];
      for (final value in [accepted, unscheduled, otherOwner, ...rejected]) {
        await repository.saveReminder(value);
      }
      final bridge = scheduler();
      await bridge.initialize();
      final restores = calls.where(
        (call) => call.method == 'restoreReminderAlarm',
      );
      expect(restores.length, 1);
      expect(restores.single.arguments, {
        'ownerId': ownerId,
        'epoch': epoch,
        'reminderId': accepted.id,
        'title': 'Nimmy reminder',
        'body': accepted.title,
        'triggerAtMillis': accepted.scheduledAt.millisecondsSinceEpoch,
      });
      expect(calls.where((call) => call.method == 'scheduleAlarm'), isEmpty);
      expect((await saved(accepted.id)).toJson(), accepted.toJson());
      expect((await saved(unscheduled.id)).toJson(), unscheduled.toJson());
      expect((await saved(otherOwner.id)).toJson(), otherOwner.toJson());
      for (final value in rejected) {
        final record = await saved(value.id);
        expect(record.notificationScheduled, false);
        expect(record.status, value.status);
        expect(record.scheduledAt, value.scheduledAt);
        expect(record.updatedAt, now);
      }
      expect(bridge.startupWarning, contains('need review'));
    },
  );

  test(
    'disabled startup clears unsupported acceptance without restoring',
    () async {
      final value = reminder(notificationScheduled: true);
      await repository.saveReminder(value);
      final bridge = scheduler(alertsEnabled: () => false);
      await bridge.initialize();
      expect(calls.map((call) => call.method), [
        'activateReminderOwner',
        'setReminderAlertsEnabled',
      ]);
      expect(calls.last.arguments, {'enabled': false});
      expect((await saved(value.id)).notificationScheduled, false);
      expect(bridge.startupWarning, contains('need review'));
    },
  );

  test('unconfirmed native alert settings prevent restoration', () async {
    mockNative(
      respond: (call) async {
        if (call.method == 'setReminderAlertsEnabled') return false;
        return nativeReply(call);
      },
    );
    final value = reminder(notificationScheduled: true);
    await repository.saveReminder(value);
    final bridge = scheduler();
    await bridge.initialize();
    expect(
      calls.where((call) => call.method == 'restoreReminderAlarm'),
      isEmpty,
    );
    expect((await saved(value.id)).notificationScheduled, false);
    expect(bridge.startupWarning, contains('need review'));
  });

  test(
    'native acceptance mismatch clears the flag and surfaces a warning',
    () async {
      mockNative(
        respond: (call) async {
          if (call.method == 'restoreReminderAlarm') {
            return {'scheduled': false, 'reason': 'acceptance_mismatch'};
          }
          return nativeReply(call);
        },
      );
      final value = reminder(notificationScheduled: true);
      await repository.saveReminder(value);
      final bridge = scheduler();
      await bridge.initialize();
      expect(
        calls.where((call) => call.method == 'restoreReminderAlarm').length,
        1,
      );
      final record = await saved(value.id);
      expect(record.notificationScheduled, false);
      expect(record.scheduledAt, value.scheduledAt);
      expect(record.title, value.title);
      expect(bridge.startupWarning, contains('need review'));
    },
  );

  test(
    'missing native bridge is unavailable and clears an unconfirmed flag',
    () async {
      mockNative(respond: (call) async => throw MissingPluginException());
      final value = reminder(notificationScheduled: true);
      await repository.saveReminder(value);
      final bridge = scheduler();
      await bridge.initialize();
      expect(bridge.startupWarning, contains('unavailable on this platform'));
      expect((await saved(value.id)).notificationScheduled, false);
      expect(await bridge.schedule(value), false);
      await bridge.closeOwnerSession();
      expect(calls.map((call) => call.method), ['activateReminderOwner']);
    },
  );

  for (final response in <Map<String, Object?>>[
    {'active': false, 'epoch': epoch},
    {'active': 'true', 'epoch': epoch},
    {'active': true},
    {'active': true, 'epoch': ''},
    {'active': true, 'epoch': 7},
  ]) {
    test('unconfirmed owner activation fails closed: $response', () async {
      mockNative(respond: (call) async => response);
      final bridge = scheduler();
      await expectLater(bridge.initialize(), throwsStateError);
      expect(bridge.isClosed, true);
      expect(await bridge.schedule(reminder()), false);
      expect(calls.map((call) => call.method), ['activateReminderOwner']);
    });
  }

  test('native ownership persistence failure propagates', () async {
    mockNative(
      respond: (call) async {
        throw PlatformException(code: 'owner_store_failed');
      },
    );
    final bridge = scheduler();
    await expectLater(
      bridge.initialize(),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'owner_store_failed',
        ),
      ),
    );
    expect(bridge.isClosed, true);
    expect(calls.map((call) => call.method), ['activateReminderOwner']);
  });

  test(
    'owner change during binding revokes the exact returned lease',
    () async {
      var active = true;
      final entered = Completer<void>();
      final activation = Completer<Object?>();
      mockNative(
        respond: (call) async {
          if (call.method == 'activateReminderOwner') {
            entered.complete();
            return await activation.future;
          }
          return nativeReply(call);
        },
      );
      final bridge = scheduler(ownerActive: () => active);
      final result = expectLater(bridge.initialize(), throwsStateError);
      await entered.future;
      active = false;
      activation.complete({'active': true, 'epoch': 'delayed-owner-epoch'});
      await result;
      expect(bridge.isClosed, true);
      expect(calls.map((call) => call.method), [
        'activateReminderOwner',
        'deactivateReminderOwner',
      ]);
      expect(calls.last.arguments, {
        'ownerId': ownerId,
        'epoch': 'delayed-owner-epoch',
      });
    },
  );

  test(
    'owner change during restore revokes the lease and stops reconciliation',
    () async {
      var active = true;
      final entered = Completer<void>();
      final restoration = Completer<Object?>();
      final first = reminder(id: 'first', notificationScheduled: true);
      final second = reminder(
        id: 'second',
        scheduledAt: now.add(const Duration(hours: 3)),
        notificationScheduled: true,
      );
      await repository.saveReminder(first);
      await repository.saveReminder(second);
      mockNative(
        respond: (call) async {
          if (call.method == 'restoreReminderAlarm') {
            entered.complete();
            return await restoration.future;
          }
          return nativeReply(call);
        },
      );
      final bridge = scheduler(ownerActive: () => active);
      final result = expectLater(bridge.initialize(), throwsStateError);
      await entered.future;
      active = false;
      restoration.complete({'scheduled': true});
      await result;
      expect(bridge.isClosed, true);
      expect(
        calls.where((call) => call.method == 'restoreReminderAlarm').length,
        1,
      );
      expect(calls.last.method, 'deactivateReminderOwner');
      expect(calls.last.arguments, {'ownerId': ownerId, 'epoch': epoch});
      expect((await saved(first.id)).toJson(), first.toJson());
      expect((await saved(second.id)).toJson(), second.toJson());
    },
  );

  test(
    'delayed schedule after session closure cannot return accepted',
    () async {
      final entered = Completer<void>();
      final scheduling = Completer<Object?>();
      mockNative(
        respond: (call) async {
          if (call.method == 'scheduleAlarm') {
            entered.complete();
            return await scheduling.future;
          }
          return nativeReply(call);
        },
      );
      final bridge = scheduler();
      await bridge.initialize();
      calls.clear();
      final pending = bridge.schedule(reminder());
      await entered.future;
      await bridge.closeOwnerSession();
      scheduling.complete({'scheduled': true});
      expect(await pending, false);
      expect(calls.map((call) => call.method), [
        'scheduleAlarm',
        'deactivateReminderOwner',
      ]);
    },
  );

  test(
    'concurrent closure shares acknowledgement and blocks new work immediately',
    () async {
      final entered = Completer<void>();
      final revocation = Completer<Object?>();
      mockNative(
        respond: (call) async {
          if (call.method == 'deactivateReminderOwner') {
            entered.complete();
            return await revocation.future;
          }
          return nativeReply(call);
        },
      );
      final bridge = scheduler();
      await bridge.initialize();
      calls.clear();
      final first = bridge.closeOwnerSession();
      final second = bridge.closeOwnerSession();
      expect(identical(first, second), true);
      expect(bridge.isClosed, true);
      expect(await bridge.schedule(reminder()), false);
      await expectLater(bridge.cancel('future-reminder'), throwsStateError);
      await entered.future;
      expect(calls.single.arguments, {'ownerId': ownerId, 'epoch': epoch});
      revocation.complete(true);
      await Future.wait([first, second]);
      await bridge.closeOwnerSession();
      expect(calls.map((call) => call.method), ['deactivateReminderOwner']);
    },
  );

  for (final failedAck in ['false', 'null', 'platform-error']) {
    test('failed revocation $failedAck retains the lease for retry', () async {
      var attempts = 0;
      mockNative(
        respond: (call) async {
          if (call.method == 'deactivateReminderOwner') {
            attempts++;
            if (attempts == 1) {
              if (failedAck == 'platform-error') {
                throw PlatformException(code: 'owner_cleanup_failed');
              }
              return failedAck == 'false' ? false : null;
            }
            return true;
          }
          return nativeReply(call);
        },
      );
      final bridge = scheduler();
      await bridge.initialize();
      calls.clear();
      await expectLater(bridge.closeOwnerSession(), throwsStateError);
      expect(bridge.isClosed, true);
      expect(await bridge.schedule(reminder()), false);
      await expectLater(bridge.cancel('future-reminder'), throwsStateError);
      await bridge.closeOwnerSession();
      await bridge.closeOwnerSession();
      expect(attempts, 2);
      expect(calls.map((call) => call.method), [
        'deactivateReminderOwner',
        'deactivateReminderOwner',
      ]);
      for (final call in calls) {
        expect(call.arguments, {'ownerId': ownerId, 'epoch': epoch});
      }
    });
  }

  test('normal initialized session preserves accepted local records', () async {
    final value = reminder(notificationScheduled: true);
    await repository.saveReminder(value);
    final bridge = scheduler();
    await bridge.initialize();
    await bridge.initialize();
    expect(bridge.isClosed, false);
    expect(bridge.startupWarning, isNull);
    expect((await saved(value.id)).toJson(), value.toJson());
    expect(calls.map((call) => call.method), [
      'activateReminderOwner',
      'setReminderAlertsEnabled',
      'restoreReminderAlarm',
    ]);
  });
}
