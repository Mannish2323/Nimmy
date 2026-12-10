import 'package:flutter/material.dart';

/// Shared chapter heading for the four journal tabs.
class PaperHeading extends StatelessWidget {
  const PaperHeading(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(title, style: Theme.of(context).textTheme.headlineLarge),
      ),
      ExcludeSemantics(
        child: Image.asset(
          'assets/paper/envelope.webp',
          width: 70,
          height: 48,
          fit: BoxFit.contain,
        ),
      ),
    ],
  );
}
