import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repomind/features/dashboard/widgets/stat_card.dart';

void main() {
  testWidgets('Stat card renders its title and value', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: StatCard(
            title: 'Repositories',
            value: '12',
            icon: Icons.folder_outlined,
            accent: Colors.blue,
          ),
        ),
      ),
    );

    expect(find.text('Repositories'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
  });
}
