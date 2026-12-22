import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaizen/core/storage/database.dart';
import 'package:kaizen/core/storage/repositories.dart';
import 'package:kaizen/features/habits/habit_store.dart';
import 'package:kaizen/main.dart';

void main() {
  test(
    'schedule edits retain past versions, replace today and persist order',
    () async {
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      addTearDown(db.close);
      final store = HabitStore(db);
      final now = DateTime.now();
      Future<void> save(
        String title,
        DateTime start, {
        Entry? original,
        int? goal,
      }) => store.save(
        original: original,
        name: title,
        description: '',
        icon: 'Read',
        color: 1,
        start: start,
        days: 127,
        goal: goal,
        reminder: goal == null ? null : now,
      );
      await save('Read', now.subtract(const Duration(days: 3)));
      final first = (await store.watch().first).single;
      await save('Read', now, original: first, goal: 3);
      final updated = (await store.watch().first).single;
      expect(updated.schedule!.weeklyGoal, 3);
      expect(updated.reminder, isNotNull);
      await save('Read', now, original: updated);
      expect(await db.select(db.habitSchedules).get(), hasLength(2));
      expect(await db.select(db.reminders).get(), isEmpty);
      await save('Walk', now);
      await store.reorder((await store.watch().first).reversed.toList());
      expect((await store.watch().first).first.habit.name, 'Walk');
    },
  );

  testWidgets('manage a habit on a compact phone', (tester) async {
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
    Future<void> tap(Finder f) async {
      await Scrollable.ensureVisible(tester.element(f), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.byTooltip('Add habit'));
    await tap(find.text('Save'));
    expect(find.text('Enter a habit name'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Read');
    await tap(find.byTooltip('Read'));
    await tester.ensureVisible(find.text('Weekly'));
    await tester.pumpAndSettle();
    await tap(find.text('Weekly'));
    await tap(find.text('Save'));
    expect(find.text('3 days/week'), findsOneWidget);
    expect(find.byIcon(Icons.drag_indicator), findsNothing);
    // Tapping the habit tile marks it done directly instead of opening the editor.
    await tap(find.text('Read'));
    expect(find.text('1/1 completed today'), findsOneWidget);
    await tap(find.byTooltip('Statistics'));
    expect(find.text('Active habits'), findsOneWidget);
    await tester.ensureVisible(find.text('Read'));
    await tap(find.text('Read'));
    await tester.ensureVisible(find.byTooltip('Previous month'));
    await tap(find.byTooltip('Previous month'));
    await tap(find.byTooltip('Next month'));
    await tester.scrollUntilVisible(
      find.text('Monthly'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(find.text('Monthly'));
    await tester.scrollUntilVisible(
      find.text('Last 13 weeks'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Last 13 weeks'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(find.byTooltip('Undo completion'));
    expect(find.text('0/1 completed today'), findsOneWidget);
    await tap(find.byTooltip('Habit options'));
    await tap(find.text('Skip day'));
    expect(find.text('Skipped'), findsOneWidget);
    await tap(find.byTooltip('Undo skip'));
    await tap(find.byTooltip('Habit options'));
    await tap(find.text('Edit'));
    await tester.enterText(find.byType(TextFormField).first, 'Study');
    await tap(find.text('Save'));
    expect(find.text('Study'), findsOneWidget);
    await tap(find.byTooltip('Habit options'));
    await tap(find.text('Archive'));
    await tap(find.byTooltip('Archived habits'));
    await tap(find.byTooltip('Habit options'));
    await tap(find.text('Restore'));
    await tap(find.byTooltip('Active habits'));
    await tap(find.byTooltip('Habit options'));
    await tap(find.text('Delete'));
    await tap(find.text('Delete'));
    expect(find.text('No habits scheduled'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });
}
