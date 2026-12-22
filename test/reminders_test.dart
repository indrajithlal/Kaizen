import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaizen/core/storage/database.dart';
import 'package:kaizen/core/storage/repositories.dart';
import 'package:kaizen/features/habits/habit_store.dart';
import 'package:kaizen/features/settings/preferences.dart';
import 'package:kaizen/features/tasks/task_store.dart';
import 'package:kaizen/features/reminders/planner.dart';

void main() {
  late AppDatabase db;
  late ReminderPlanner planner;
  final now = DateTime(2024, 1, 1, 10); // Monday
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    planner = ReminderPlanner(db);
  });
  tearDown(() => db.close());
  Future<int> habit({int days = 127, int? goal}) async {
    await HabitStore(db).save(
      name: 'Read',
      description: '',
      icon: 'Read',
      color: 0,
      start: now,
      days: days,
      goal: goal,
      reminder: now,
      target: 15,
      kind: 'duration',
    );
    return (await db.select(db.habits).getSingle()).id;
  }

  test('simultaneous deadlines and task completion are idempotent', () async {
    final store = TaskStore(db);
    await store.save(
      title: 'A',
      due: now,
      repeat: 'Daily',
      steps: [(title: 'One', done: true)],
    );
    await store.save(title: 'B', due: now);
    await store.save(title: 'Silent', due: now, notifyAtDue: false);
    final before = await planner.plan(now.subtract(const Duration(seconds: 1)));
    expect(before.next, now.millisecondsSinceEpoch);
    final plan = await planner.plan(now);
    expect(plan.due, hasLength(2));
    final key =
        plan.due.singleWhere((item) => item['title'] == 'A')['key'] as String;
    for (int i = 0; i < 2; i++) {
      final result = await planner.plan(now, complete: key);
      expect(result.due.single['title'], 'B');
      expect(result.next, DateTime(2024, 1, 2, 10).millisecondsSinceEpoch);
    }
    final board = await store.watch().first;
    expect(board.tasks, hasLength(4));
    expect(board.tasks.where((t) => t.completed), hasLength(1));
    expect(
      board
          .steps[board.tasks.singleWhere((t) => t.previousId != null).id]!
          .single
          .done,
      false,
    );
  });

  test(
    'weekly target suppresses additional reminders after notification completion',
    () async {
      await habit(goal: 1);
      final key = (await planner.plan(now)).due.single['key'] as String;
      final result = await planner.plan(now, complete: key);
      expect(result.due, isEmpty);
      expect(result.next, DateTime(2024, 1, 8, 10).millisecondsSinceEpoch);
      expect((await db.select(db.habitLogs).getSingle()).amount, 15);
    },
  );

  test('skips, archived habits, selected weekdays and stale actions', () async {
    final id = await habit(days: 5);
    final key = (await planner.plan(now)).due.single['key'] as String;
    await HabitStore(db).record(id, now, 0, skip: true);
    final result = await planner.plan(now, complete: key);
    expect(result.due, isEmpty);
    expect(result.next, DateTime(2024, 1, 3, 10).millisecondsSinceEpoch);
    expect((await db.select(db.habitLogs).getSingle()).skipped, true);
    await db
        .update(db.habits)
        .write(const HabitsCompanion(archived: Value(true)));
    expect((await planner.plan(now)).next, isNull);
  });

  test(
    'rebuild uses stored local minutes and suppresses old missed alerts',
    () async {
      await habit();
      await db
          .update(db.reminders)
          .write(const RemindersCompanion(localMinutes: Value(675)));
      expect(
        (await planner.plan(now)).next,
        DateTime(2024, 1, 1, 11, 15).millisecondsSinceEpoch,
      );
      expect((await planner.plan(now)).nextIsHabit, true);
      await TaskStore(
        db,
      ).save(title: 'Old', due: now.subtract(const Duration(days: 1)));
      expect((await planner.plan(now)).due, isEmpty);
    },
  );

  test('reminder plan includes selected habit reminder mode', () async {
    final settings = SettingsRepository(db);
    expect(
      (await planner.plan(now)).toMap()['habitReminderMode'],
      HabitReminderMode.alarmNotification.name,
    );
    await settings.set(PreferenceKey.habitReminderMode, 'notification');
    expect(
      (await planner.plan(now)).toMap()['habitReminderMode'],
      HabitReminderMode.notification.name,
    );
    await settings.set(PreferenceKey.habitReminderMode, 'alarmLoud');
    expect(
      (await planner.plan(now)).toMap()['habitReminderMode'],
      HabitReminderMode.alarmLoud.name,
    );
    await settings.set(PreferenceKey.habitReminderMode, 'unknown');
    expect(
      (await planner.plan(now)).toMap()['habitReminderMode'],
      HabitReminderMode.alarmNotification.name,
    );
  });
}
