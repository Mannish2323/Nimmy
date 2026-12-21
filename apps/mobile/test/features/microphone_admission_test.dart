import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/features/voice/microphone_admission.dart';

void main() {
  testWidgets('a grant waits for foreground and a cancelled tap never starts', (tester) async {
    final binding = tester.binding;
    addTearDown(() => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    var current = true;
    final stopped = microphoneAdmitted(null, () => current);
    final active = microphoneAdmitted(null, () => true);
    await tester.pump(const Duration(milliseconds: 100));
    current = false;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 50));
    expect(await active, isTrue);
    expect(await stopped, isFalse);
  });
}
