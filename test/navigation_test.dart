import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:kaizen/core/storage/database.dart';
import 'package:kaizen/core/storage/repositories.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kaizen/main.dart';

void main() {
  testWidgets('Habits opens first and all tabs work on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const KaizenApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No habits scheduled'), findsOneWidget);
    for (final entry in {
      'Tasks': 'No tasks yet',
      'Notes': 'No notes yet',
      'Timer': 'Screen Timeout',
      'Habits': 'No habits scheduled',
    }.entries) {
      await tester.tap(find.widgetWithText(NavigationDestination, entry.key));
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });
}
