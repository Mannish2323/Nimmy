import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/services/permissions/permission_service.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter.baseflow.com/permissions/methods');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  var reportedStatus = PermissionStatus.denied;

  setUp(() {
    calls.clear();
    reportedStatus = PermissionStatus.denied;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'checkPermissionStatus':
          return reportedStatus.index;
        case 'requestPermissions':
          return <int, int>{
            for (final value in (call.arguments as List).cast<int>())
              value: PermissionStatus.granted.index,
          };
        default:
          throw MissingPluginException('Unexpected permission method');
      }
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('reading denied microphone status does not request access', () async {
    final service = PermissionService();

    expect(
      await service.status(NimmyPermission.microphone),
      NimmyPermissionStatus.denied,
    );
    expect(calls.map((call) => call.method), ['checkPermissionStatus']);
    expect(calls.single.arguments, Permission.microphone.value);
  });

  test('reading notification status does not request access', () async {
    final service = PermissionService();

    expect(
      await service.status(NimmyPermission.notifications),
      NimmyPermissionStatus.denied,
    );
    expect(calls.map((call) => call.method), ['checkPermissionStatus']);
    expect(calls.single.arguments, Permission.notification.value);
  });

  const expectedStatuses = <PermissionStatus, NimmyPermissionStatus>{
    PermissionStatus.granted: NimmyPermissionStatus.allowed,
    PermissionStatus.limited: NimmyPermissionStatus.allowed,
    PermissionStatus.provisional: NimmyPermissionStatus.allowed,
    PermissionStatus.restricted: NimmyPermissionStatus.restricted,
    PermissionStatus.permanentlyDenied: NimmyPermissionStatus.permanentlyDenied,
  };
  for (final entry in expectedStatuses.entries) {
    final platformStatus = entry.key;
    test('status preserves $platformStatus without prompting', () async {
      reportedStatus = platformStatus;

      expect(
        await PermissionService().status(NimmyPermission.microphone),
        entry.value,
      );
      expect(calls.map((call) => call.method), ['checkPermissionStatus']);
    });
  }

  test('only an explicit request asks for permission', () async {
    final service = PermissionService();
    expect(
      await service.status(NimmyPermission.microphone),
      NimmyPermissionStatus.denied,
    );
    calls.clear();

    expect(
      await service.request(NimmyPermission.microphone),
      NimmyPermissionStatus.allowed,
    );
    expect(calls.map((call) => call.method), ['checkPermissionStatus', 'requestPermissions']);
    expect(calls.first.arguments, Permission.microphone.value);
    expect(calls.last.arguments, [Permission.microphone.value]);
  });

  test('granted microphone access never opens another prompt', () async {
    reportedStatus = PermissionStatus.granted;
    expect(await PermissionService().request(NimmyPermission.microphone),
        NimmyPermissionStatus.allowed);
    expect(calls.map((call) => call.method), ['checkPermissionStatus']);
    expect(calls.single.arguments, Permission.microphone.value);
  });
}
