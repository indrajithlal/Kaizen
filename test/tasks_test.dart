import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaizen/core/storage/database.dart';
import 'package:kaizen/core/storage/repositories.dart';
import 'package:kaizen/features/tasks/task_store.dart';
import 'package:kaizen/features/tasks/tasks_page.dart';

void main() {
  group('Task store', () {
    late AppDatabase db;
    late TaskStore store;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      store = TaskStore(db);
    });
    tearDown(() => db.close());

    test(
      'reopening an earlier week preserves later completed occurrences',
      () async {
        await store.save(
          title: 'Review',
          due: DateTime(2026, 12, 1),
          repeat: 'Weekly',
        );
        final first = (await store.watch().first).tasks.single;
        await store.toggle(first);
        final second = (await store.watch().first).tasks.last;
        await store.toggle(second);
        await store.toggle(first.copyWith(completed: true));
        final board = await store.watch().first;
        expect(board.tasks.length, 3);
        expect(board.tasks[1].completed, true);
        expect(board.tasks[1].previousId, isNull);
        expect(board.tasks.last.dueAt, DateTime(2026, 12, 15));
      },
    );
    test(
      'monthly completion resets subtasks and undo restores original',
      () async {
        await store.save(
          title: 'Rent',
          due: DateTime(2028, 1, 31, 9),
          repeat: 'Monthly',
          steps: [(title: 'Check', done: true)],
        );
        final task = (await store.watch().first).tasks.single;
        await store.toggle(task);
        await store.toggle(task);
        final board = await store.watch().first;
        final next = board.tasks.singleWhere((t) => !t.completed);
        expect(next.dueAt, DateTime(2028, 2, 29, 9));
        expect(board.steps[next.id]!.single.done, false);
        await store.toggle(board.tasks.singleWhere((t) => t.completed));
        final restored = await store.watch().first;
        expect(restored.tasks.single.completed, false);
        expect(restored.steps[task.id]!.single.done, true);
      },
    );
    test('reopening never discards a changed successor', () async {
      await store.save(
        title: 'Run',
        due: DateTime(2026, 12, 31),
        repeat: 'Daily',
      );
      await store.toggle((await store.watch().first).tasks.single);
      final board = await store.watch().first;
      final next = board.tasks.singleWhere((t) => !t.completed);
      expect(next.dueAt, DateTime(2027));
      await store.save(
        old: next,
        title: 'Swim',
        due: next.dueAt,
        repeat: 'Daily',
      );
      await store.toggle(board.tasks.singleWhere((t) => t.completed));
      expect(
        (await store.watch().first).tasks.map((t) => t.title),
        containsAll(['Run', 'Swim']),
      );
    });
    test(
      'filters and reordering keep hidden tasks in their positions',
      () async {
        final now = DateTime(2026, 12, 31, 12);
        await store.save(
          title: 'A',
          due: DateTime(2026, 12, 31, 11),
          priority: 3,
        );
        await store.save(title: 'B', due: DateTime(2027));
        await store.save(title: 'C', due: DateTime(2026, 12, 31, 13));
        final tasks = (await store.watch().first).tasks;
        expect(matchesDate(tasks.first, TaskFilter.overdue, now), true);
        expect(matchesDate(tasks[1], TaskFilter.upcoming, now), true);
        await store.reorder(
          tasks,
          tasks.where((t) => matchesDate(t, TaskFilter.today, now)).toList(),
          0,
          1,
        );
        expect((await store.watch().first).tasks.map((t) => t.title), [
          'C',
          'B',
          'A',
        ]);
      },
    );
  });

  testWidgets(
    'lists, editor, swipe, undo and completed history on small phone',
    (tester) async {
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
          child: const MaterialApp(home: TasksPage()),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.byTooltip('Add list'));
      await tester.enterText(find.byType(TextFormField), 'Home');
      await tap(find.text('Save'));
      expect(find.widgetWithText(ChoiceChip, 'Home'), findsOneWidget);
      expect(find.byTooltip('Edit list'), findsOneWidget);
      await tap(find.byTooltip('Add task'));
      await tap(find.text('Save'));
      expect(find.text('Enter a task name'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).first, 'Dishes');
      await tap(find.text('High'));
      await tester.enterText(find.byType(TextField).last, 'Rinse');
      await tap(find.text('Save'));
      expect(find.textContaining('0/1 subtasks'), findsOneWidget);
      expect(find.byIcon(Icons.drag_indicator), findsNothing);
      await tester.drag(find.text('Dishes'), const Offset(260, 0));
      await tester.pumpAndSettle();
      await tap(find.text('Undo'));
      // Tapping a task with subtasks expands it; completing the last subtask auto-completes parent.
      await tap(find.text('Dishes'));
      expect(find.text('Rinse'), findsOneWidget);
      await tap(find.text('Rinse'));
      await tap(find.text('Completed (1)'));
      // Expanding the completed task and unchecking the subtask reopens the parent.
      await tap(find.text('Dishes'));
      await tap(find.text('Rinse'));
      expect(find.textContaining('0/1 subtasks'), findsOneWidget);
      expect(find.text('Completed (1)'), findsNothing);
      await tester.drag(find.text('Dishes'), const Offset(-260, 0));
      await tester.pumpAndSettle();
      await tap(find.text('Delete'));
      expect(find.text('No tasks yet'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await db.close();
    },
  );
}
