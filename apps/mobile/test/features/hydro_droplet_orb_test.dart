import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nimmy/features/nimmy_orb/hydro_droplet_motion.dart';
import 'package:nimmy/features/nimmy_orb/nimmy_orb_widget.dart';
import 'package:nimmy/models/companion_config.dart';

const _captureKey = Key('droplet_test_capture');
Widget _scene({
  double? level,
  bool reduced = true,
  bool ticker = true,
  NimmyOrbState state = NimmyOrbState.idle,
}) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
    child: child!,
  ),
  home: Scaffold(
    body: Center(
      child: TickerMode(
        enabled: ticker,
        child: RepaintBoundary(
          key: _captureKey,
          child: NimmyOrbWidget(
            size: 240,
            state: state,
            audioLevel: level,
            style: NimmyOrbStyle.droplets,
          ),
        ),
      ),
    ),
  ),
);

Future<Uint8List> _pixels(WidgetTester tester, {String? preview}) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    try {
      final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final directory = Platform.environment['NIMMY_PREVIEW_DIR'];
      if (directory != null && preview != null) {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory(directory).create(recursive: true);
        await File('$directory/$preview')
            .writeAsBytes(png!.buffer.asUint8List());
      }
      return Uint8List.fromList(raw!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
  return bytes!;
}

void main() {
  test('touch spring converges and clamps a long frame delta', () {
    final motion = HydroDropletMotion();
    final bounded = HydroDropletMotion();
    addTearDown(motion.dispose);
    addTearDown(bounded.dispose);
    motion.touch(const Offset(0.8, -0.4));
    bounded.touch(const Offset(0.8, -0.4));
    motion.advance(20);
    bounded.advance(1 / 30);
    expect(motion.displacement, bounded.displacement);
    expect(motion.velocity, bounded.velocity);
    for (var i = 0; i < 120; i++) {
      motion.advance(1 / 60);
    }
    expect((motion.displacement - motion.target).distance, lessThan(0.001));
    motion.release();
    for (var i = 0; i < 180; i++) {
      motion.advance(1 / 60);
    }
    expect(motion.displacement.distance, lessThan(0.001));
    expect(motion.velocity.distance, lessThan(0.001));
  });

  test('null and nonfinite input are not measured audio', () {
    final motion = HydroDropletMotion();
    addTearDown(motion.dispose);
    motion.setAudioLevel(0.8, settle: true);
    expect(motion.measured, isTrue);
    expect(motion.energy, 0.8);
    motion.setAudioLevel(null, settle: true);
    expect(motion.measured, isFalse);
    expect(motion.energy, 0);
    motion.setAudioLevel(double.nan, settle: true);
    expect(motion.measured, isFalse);
    expect(motion.energy, 0);
    motion.setAudioLevel(double.infinity, settle: true);
    expect(motion.measured, isFalse);
    motion.setAudioLevel(5, settle: true);
    expect(motion.energy, 1);
  });

  testWidgets(
    'rendered sphere contains individual droplets and transparent interior gaps',
    (tester) async {
      await tester.pumpWidget(_scene());
      await tester.pump();
      final pixels = await _pixels(tester, preview: 'nimmy-droplets-ready.png');
      var painted = 0;
      var gaps = 0;
      for (var y = 45; y < 195; y++) {
        for (var x = 45; x < 195; x++) {
          final dx = x - 120;
          final dy = y - 120;
          if (dx * dx + dy * dy > 75 * 75) continue;
          final alpha = pixels[(y * 240 + x) * 4 + 3];
          if (alpha > 16) painted++;
          if (alpha == 0) gaps++;
        }
      }
      expect(
        painted,
        greaterThan(1000),
        reason: 'The orb must contain visible droplets, not an empty canvas.',
      );
      expect(
        gaps,
        greaterThan(500),
        reason:
            'The body must remain open between droplets, not a filled shell.',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'measured level changes geometry and null restores activity-only rendering',
    (tester) async {
      await tester.pumpWidget(_scene(state: NimmyOrbState.listening));
      await tester.pump();
      final idle = await _pixels(tester);
      await tester.pumpWidget(_scene(state: NimmyOrbState.listening, level: 1));
      await tester.pump();
      final input = await _pixels(tester, preview: 'nimmy-droplets-input.png');
      expect(input, isNot(orderedEquals(idle)));
      await tester.pumpWidget(_scene(state: NimmyOrbState.listening));
      await tester.pump();
      expect(await _pixels(tester), orderedEquals(idle));
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'ticker mode and app background pause work and resume without disposal leaks',
    (tester) async {
      await tester.pumpWidget(_scene(reduced: false, ticker: false));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(_scene(reduced: false));
      await tester.pump(const Duration(milliseconds: 20));
      expect(tester.binding.hasScheduledFrame, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      expect(tester.binding.hasScheduledFrame, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 6));
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
