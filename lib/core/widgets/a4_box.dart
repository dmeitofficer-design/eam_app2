// lib/core/widgets/a4_box.dart
//
// A box for a PDF preview: full width so the text stays readable, A4-tall at
// most but never taller than the window, so on a short laptop screen the PDF
// scrolls inside the box instead of running off the screen.

import 'dart:math';

import 'package:flutter/material.dart';

class A4Box extends StatelessWidget {
  const A4Box({super.key, required this.child});
  final Widget child;

  static const ratio = 1.414;

  /// Height of the box for [maxWidth] room in a window [windowHeight] tall.
  /// Leaves room for the app bar; 360 keeps it readable in tiny windows.
  static double heightFor(double maxWidth, double windowHeight) =>
      min(maxWidth * ratio, max(360, windowHeight - 96));

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) =>
            SizedBox(height: heightFor(box.maxWidth, MediaQuery.sizeOf(context).height), child: child),
      );
}
