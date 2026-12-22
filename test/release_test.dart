import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaizen/core/storage/database.dart';
import 'package:kaizen/core/storage/repositories.dart';
import 'package:kaizen/features/habits/analytics.dart';
import 'package:kaizen/features/habits/habit_store.dart';
import 'package:kaizen/features/habits/tracking.dart';
import 'package:kaizen/features/settings/backup.dart';
import 'package:kaizen/features/tasks/task_store.dart';

AppDatabase _memoryDb() => AppDatabase(
  DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true),
);

void main() {
  test('backup preserves habit reminder mode, timer mode, and Pomodoro duration', () async {
    final db = _memoryDb();
    addTearDown(db.close);
    final prefs = SettingsRepository(db);
    await prefs.set(PreferenceKey.habitReminderMode, 'alarmLoud');
    await prefs.set(PreferenceKey.timerMode, 'pomodoro');
    await prefs.set(PreferenceKey.lastPomodoroSeconds, '2700');
    await prefs.set(PreferenceKey.lastTimerSeconds, '900');

    final service = BackupService(db);
    final raw = await service.exportJson(now: DateTime.utc(2026, 12, 22));
    await service.resetAll();
    expect(await db.select(db.preferences).get(), isEmpty);

    await service.restore(service.parseAndValidate(raw));
    expect(await prefs.watch(PreferenceKey.habitReminderMode).first, 'alarmLoud');
    expect(await prefs.watch(PreferenceKey.timerMode).first, 'pomodoro');
    expect(await prefs.watch(PreferenceKey.lastPomodoroSeconds).first, '2700');
    expect(await prefs.watch(PreferenceKey.lastTimerSeconds).first, '900');
  });

  test('streaks stay exact across leap day and year boundary', () {
    final schedules = [
      const HabitSchedule(
        id: 1,
        habitId: 1,
        effectiveDay: '2024-02-27',
        weekdays: 127,
        dailyTarget: 1,
        goalKind: 'check',
      ),
    ];
    final logs = {
      for (final day in ['2024-02-27', '2024-02-28', '2024-02-29', '2024-03-01'])
        day: HabitLog(
          id: day.hashCode,
          habitId: 1,
          day: day,
          amount: 1,
          skipped: false,
        ),
    };
    final p = progressFor(schedules, logs, DateTime(2024, 3, 1));
    expect(p.current, 4);
    expect(p.best, 4);

    // Weekly habit across Dec 30 (Mon) -> Jan 5 (Sun).
    final weekly = [
      const HabitSchedule(
        id: 2,
        habitId: 2,
        effectiveDay: '2024-12-30',
        weekdays: 127,
        weeklyGoal: 2,
        dailyTarget: 1,
        goalKind: 'check',
      ),
    ];
    final yearLogs = {
      '2024-12-31': const HabitLog(
        id: 1,
        habitId: 2,
        day: '2024-12-31',
        amount: 1,
        skipped: false,
      ),
      '2025-01-02': const HabitLog(
        id: 2,
        habitId: 2,
        day: '2025-01-02',
        amount: 1,
        skipped: false,
      ),
    };
    final report = HabitReport(weekly, yearLogs, DateTime(2025, 1, 5));
    expect(report.range().percent, '100%');
    expect(report.streak.current, 1);
  });

  test('multi-subtask completion completes and reopens parent accurately', () async {
    final db = _memoryDb();
    addTearDown(db.close);
    final store = TaskStore(db);
    final id = await store.save(
      title: 'Pack',
      steps: [
        (title: 'Passport', done: false),
        (title: 'Charger', done: false),
      ],
    );
    var board = await store.watch().first;
    var task = board.tasks.singleWhere((t) => t.id == id);
    var steps = board.subtaskRows[id]!;

    // First subtask alone does not complete parent.
    expect(await store.toggleSubtask(task, steps[0]), SubtaskOutcome.unchanged);
    board = await store.watch().first;
    task = board.tasks.singleWhere((t) => t.id == id);
    expect(task.completed, false);

    // Final subtask completes parent.
    steps = board.subtaskRows[id]!;
    expect(
      await store.toggleSubtask(task, steps[1]),
      SubtaskOutcome.completedParent,
    );
    board = await store.watch().first;
    task = board.tasks.singleWhere((t) => t.id == id);
    expect(task.completed, true);

    // Unchecking either subtask reopens parent.
    steps = board.subtaskRows[id]!;
    expect(
      await store.toggleSubtask(task, steps[0]),
      SubtaskOutcome.reopenedParent,
    );
    board = await store.watch().first;
    expect(board.tasks.singleWhere((t) => t.id == id).completed, false);
  });

  test('analytics and backup stay fast on larger habit history', () async {
    final db = _memoryDb();
    addTearDown(db.close);
    final base = DateTime(2026, 1, 1);
    final habitIds = <int>[];
    await db.transaction(() async {
      for (int h = 0; h < 20; h++) {
        final id = await db
            .into(db.habits)
            .insert(HabitsCompanion.insert(name: 'Habit $h'));
        habitIds.add(id);
        await db
            .into(db.habitSchedules)
            .insert(
              HabitSchedulesCompanion.insert(
                habitId: id,
                effectiveDay: dayKey(base),
              ),
            );
        await db.batch((b) {
          b.insertAll(db.habitLogs, [
            for (int d = 0; d < 90; d++)
              HabitLogsCompanion.insert(
                habitId: id,
                day: dayKey(base.add(Duration(days: d))),
                amount: d.isEven ? 1 : 0,
                skipped: Value(d % 15 == 0),
              ),
          ]);
        });
      }
    });

    final sw = Stopwatch()..start();
    final json = await BackupService(db).exportJson(now: base);
    final preview = BackupService(db).parseAndValidate(json);
    sw.stop();

    expect(preview.summary.habits, 20);
    expect(preview.summary.habitLogs, 1800);
    expect(sw.elapsedMilliseconds, lessThan(5000));
  });
}
