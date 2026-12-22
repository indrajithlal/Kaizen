import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaizen/core/storage/database.dart';
import 'package:kaizen/core/storage/repositories.dart';
import 'package:kaizen/core/theme.dart';
import 'package:kaizen/features/habits/habit_editor.dart';
import 'package:kaizen/main.dart';
import 'package:kaizen/shared/state_views.dart';

AppDatabase _memoryDb() => AppDatabase(
  DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true),
);

double _contrastRatio(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  final light = l1 > l2 ? l1 : l2;
  final dark = l1 > l2 ? l2 : l1;
  return (light + 0.05) / (dark + 0.05);
}

void main() {
  test('Nord palette meets WCAG AA contrast for primary text and buttons', () {
    expect(_contrastRatio(Nord.ink, Nord.snow), greaterThan(7.0));
    expect(_contrastRatio(Nord.muted, Nord.snow), greaterThan(4.5));
    expect(_contrastRatio(Nord.snow, Nord.slate), greaterThan(7.0));
    expect(_contrastRatio(Nord.ink, Nord.card), greaterThan(7.0));
    expect(_contrastRatio(Nord.muted, Nord.card), greaterThan(4.5));
  });

  testWidgets('EmptyState and ErrorState render and invoke retry', (
    tester,
  ) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: nordTheme,
        home: Scaffold(
          body: Column(
            children: [
              const EmptyState(
                icon: Icons.inbox_outlined,
                title: 'Nothing here',
                subtitle: 'Add an item to start.',
              ),
              ErrorState(
                message: 'Load failed',
                onRetry: () => retried = true,
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Nothing here'), findsOneWidget);
    expect(find.text('Add an item to start.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retried, true);
  });

  for (final scenario in const [
    (label: 'compact 1.3x', size: Size(320, 568), scale: 1.3),
    (label: 'phone 1.5x', size: Size(412, 915), scale: 1.5),
    (label: 'landscape 1.0x', size: Size(800, 480), scale: 1.0),
  ]) {
    testWidgets('all tabs and settings fit cleanly on ${scenario.label}', (
      tester,
    ) async {
      tester.view.physicalSize = scenario.size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final db = _memoryDb();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MediaQuery(
            data: MediaQueryData(
              size: scenario.size,
              textScaler: TextScaler.linear(scenario.scale),
            ),
            child: const KaizenApp(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final tab in ['Tasks', 'Notes', 'Timer', 'Habits']) {
        await tester.tap(find.widgetWithText(NavigationDestination, tab));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Settings'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await db.close();
    });
  }

  testWidgets('habit editor weekly goal controls have accessibility tooltips', (
    tester,
  ) async {
    final db = _memoryDb();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: nordTheme, home: const HabitEditor()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Weekly'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weekly'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Decrease days per week'), findsOneWidget);
    expect(find.byTooltip('Increase days per week'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });
}
