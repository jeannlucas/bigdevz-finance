import 'package:bigdevz_finance/ui/app_brand.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final l = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (l[1] + 0.05) / (l[0] + 0.05);
}

void main() {
  for (final (brightness, background) in [
    (Brightness.light, Colors.white),
    (Brightness.dark, const Color(0xFF1E293B)),
  ]) {
    testWidgets('marca do topo é legível no tema ${brightness.name}', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const Scaffold(body: BrandHeader(compact: true)),
        ),
      );
      final color = tester.widget<Text>(find.text('.Z')).style!.color!;
      expect(_contrast(color, background), greaterThanOrEqualTo(4.5));
    });
  }
}
