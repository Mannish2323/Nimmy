import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/features/nimmy_orb/holographic_wire_orb.dart';
import 'package:nimmy/models/nimmy_state.dart';

void main() {
  testWidgets('holographic fallback responds to taps and settles with reduced motion', (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(home: Center(child: HolographicWireOrb(
      size: 120, state: NimmyOrbState.confirming, audioLevel: .6,
      reduceMotion: true, onTap: () => taps++,
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(HolographicWireOrb));
    expect(taps, 1);
    expect(tester.takeException(), isNull);
  });
}
