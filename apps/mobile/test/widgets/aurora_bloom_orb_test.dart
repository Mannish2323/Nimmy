import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/features/nimmy_orb/aurora_bloom_orb.dart';
import 'package:nimmy/features/nimmy_orb/nimmy_orb_widget.dart';

void main() {
  testWidgets('Aurora Bloom facade renders each real state with reduced motion', (
    tester,
  ) async {
    for (final state in NimmyOrbState.values) {
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Center(child: NimmyOrbWidget(
            size: 156, auroraBloom: true, state: state,
            audioLevel: state == NimmyOrbState.speaking ? .8 : double.nan,
          )),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(AuroraBloomOrb), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('motion is active, taps work, and power saving settles it', (
    tester,
  ) async {
    var taps = 0;
    Widget screen(bool powerSave) => MaterialApp(home: Center(
      child: AuroraBloomOrb(
        size: 220, state: NimmyOrbState.listening,
        onTap: () => taps++, audioLevel: .6, powerSave: powerSave,
      ),
    ));
    await tester.pumpWidget(screen(false));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.tap(find.byType(AuroraBloomOrb));
    expect(taps, 1);
    await tester.pumpWidget(screen(true));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.takeException(), isNull);
  });
}
