import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/features/dashboard/jelly_hero.dart';
import 'package:nimmy/features/voice/voice_screen.dart';
import 'package:nimmy/models/nimmy_state.dart';

void main() {
  test('a Talk tap cannot be reused by a restored route', () {
    final request = VoiceLaunchRequest();
    expect(request.consume(), isTrue);
    expect(request.consume(), isFalse);
    expect(const VoiceScreen().launchRequest, isNull);
  });

  for (final reduced in [false, true]) {
    testWidgets(
      'Jelly settles at narrow width, shows actual state, and unfolds (reduced = $reduced)',
      (tester) async {
        final events = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  size: const Size(320, 600),
                  textScaler: TextScaler.linear(1.6),
                  disableAnimations: reduced,
                ),
                child: SizedBox(
                  width: 276,
                  child: JellyHero(
                    state: NimmyOrbState.thinking,
                    onCompanion: () => events.add('3d'),
                    onStudio: () => events.add('studio'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Thinking'), findsOneWidget);
        final surface = find
            .descendant(
              of: find.byType(JellyHero),
              matching: find.byType(CustomPaint),
            )
            .first;
        if (!reduced) await tester.drag(surface, const Offset(58, 0));
        await tester.pumpAndSettle();
        expect(events, isEmpty);
        await tester.tap(surface);
        expect(
          events,
          isEmpty,
          reason: 'Touch is for Jelly, never mic consent.',
        );
        expect(find.text('Bubble Studio'), findsNothing);
        await tester.tap(find.byKey(const Key('jelly_fold')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('3D companion'));
        await tester.tap(find.text('Bubble Studio'));
        expect(events, ['3d', 'studio']);
        await tester.tap(find.byKey(const Key('jelly_fold')));
        await tester.pumpAndSettle();
        expect(find.text('Bubble Studio'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
