import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PaperSurface extends StatelessWidget {
  const PaperSurface({super.key, required this.child});

  static const cream = Color(0xFFFAF1E9);
  static const lavender = Color(0xFFECDEF2);
  static const plum = Color(0xFF603473);
  static const ink = Color(0xFF301530);
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(seedColor: plum)
        .copyWith(primary: plum, surface: cream, onSurface: ink);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Theme(
        data: ThemeData(
          colorScheme: scheme,
          scaffoldBackgroundColor: cream,
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
          ),
        ),
        // Tiles paint their ink on this surface instead of behind an opaque box.
        child: Material(color: cream, child: child),
      ),
    );
  }
}
