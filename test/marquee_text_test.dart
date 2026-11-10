import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spotilark/features/player/presentation/widgets/marquee_text.dart';

Widget _host(String text) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 120,
            child: MarqueeText(
              text: text,
              style: const TextStyle(fontSize: 16),
              startDelay: const Duration(milliseconds: 100),
            ),
          ),
        ),
      ),
    );

void main() {
  testWidgets('overflowing title scrolls itself then parks', (tester) async {
    const text = 'A DJ DO BAILE GORDINHO BOLA DE FUEGO';
    await tester.pumpWidget(_host(text));

    final title = find.text(text);
    final start = tester.getTopLeft(title).dx;

    // Before the start delay the title rests at its left edge.
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.getTopLeft(title).dx, start);

    // Once the marquee runs the glyphs travel left (the tail is revealed).
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getTopLeft(title).dx, lessThan(start - 10));

    // Dispose while a hold timer is pending — the widget must cancel it.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('title that fits never moves', (tester) async {
    const text = 'Short';
    await tester.pumpWidget(_host(text));

    final title = find.text(text);
    final start = tester.getTopLeft(title).dx;

    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(seconds: 2));
    expect(tester.getTopLeft(title).dx, start);
    expect(tester.widget<Text>(title).overflow, TextOverflow.ellipsis);
  });
}
