import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:spotilark/features/search/presentation/widgets/search_section_header.dart';

void main() {
  testWidgets('SearchSectionHeader shows count, arrow and toggles', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SearchSectionHeader(
            title: 'In your library',
            count: 3,
            collapsed: false,
            onToggle: () => taps++,
          ),
        ),
      ),
    );

    expect(find.text('In your library (3)'), findsOneWidget);
    expect(find.byIcon(Icons.expand_less), findsOneWidget);
    await tester.tap(find.byType(SearchSectionHeader));
    expect(taps, 1);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SearchSectionHeader(
            title: 'In your library',
            count: 3,
            collapsed: true,
            onToggle: () => taps++,
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.expand_more), findsOneWidget);
  });
}
