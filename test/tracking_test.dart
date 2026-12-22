import 'package:kaizen/features/habits/analytics.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaizen/core/storage/database.dart';
import 'package:kaizen/features/habits/habit_store.dart';
import 'package:kaizen/features/habits/tracking.dart';

DateTime date(int n) => DateTime(2026, 1, n);
HabitSchedule schedule({
  int start = 5,
  int mask = 127,
  int? weekly,
  int target = 1,
}) => HabitSchedule(
  id: start,
  habitId: 1,
  effectiveDay: dayKey(date(start)),
  weekdays: mask,
  weeklyGoal: weekly,
  dailyTarget: target,
  goalKind: 'count',
);
Map<String, HabitLog> logs(Map<int, int> amounts) => {
  for (final e in amounts.entries)
    dayKey(date(e.key)): HabitLog(
      id: e.key,
      habitId: 1,
      day: dayKey(date(e.key)),
      amount: e.value.abs(),
      skipped: e.value < 0,
    ),
};

void main() {
  test(
    'analytics uses past targets and excludes skipped and unscheduled days',
    () {
      final r = HabitReport(
        [schedule(mask: 5), schedule(start: 8, target: 5)],
        logs({5: 1, 7: -1, 8: 3, 9: 5}),
        date(9),
      );
      expect(r.range().percent, '67%');
      expect(r.range().skips, 1);
      expect(r.range(date(6), date(7)).rate, isNull);
      expect(r.days[civil(date(8))]!.amount, 3);
      expect(
        combined([
          r,
          HabitReport([schedule()], {}, date(5)),
        ]).percent,
        '50%',
      );
    },
  );
  test('weekly quota is not duplicated at month boundaries', () {
    final r = HabitReport(
      [schedule(start: 26, weekly: 2)],
      logs({26: 1}),
      date(32),
    );
    expect(r.range().due, 2);
    expect(r.range(null, date(31)).due, 1);
    expect(r.range(date(32)).due, 1);
    expect(r.range().percent, '50%');
  });
  test('extra weekly completions count without inflating percentages', () {
    final score = HabitReport(
      [schedule(weekly: 2)],
      logs({5: 1, 6: 1, 7: 1}),
      date(11),
    ).range();
    expect(score.completions, 3);
    expect(score.earned, 2);
    expect(score.percent, '100%');
  });
  test(
    'a new day clears progress without breaking the streak until missed',
    () {
      final history = logs({5: 1, 6: 1, 7: -1});
      final today = progressFor([schedule()], history, date(8));
      expect(today.current, 2);
      expect(today.done, false);
      expect(today.due, true);
      expect(progressFor([schedule()], history, date(7)).due, false);
      final missed = progressFor([schedule()], history, date(9));
      expect(missed.current, 0);
      expect(missed.best, 2);
    },
  );
  test('weekday gaps, historical corrections and revised targets', () {
    final versions = [schedule(mask: 5), schedule(start: 8, target: 10)];
    final history = logs({5: 1, 7: 1, 8: 4});
    expect(progressFor(versions, history, date(4)).scheduled, false);
    expect(progressFor(versions, history, date(6)).scheduled, false);
    final partial = progressFor(versions, history, date(8));
    expect(partial.current, 2);
    expect(partial.done, false);
    expect(partial.amount, 4);
    history.addAll(logs({8: 10}));
    expect(progressFor(versions, history, date(9)).current, 3);
  });
  test(
    'weekly goals increment once, reset on Monday and break after missed week',
    () {
      final versions = [schedule(weekly: 2)];
      final history = logs({5: 1, 6: 1, 7: 1, 12: 1});
      expect(progressFor(versions, history, date(8)).due, false);
      final monday = progressFor(versions, history, date(12));
      expect(monday.weekCount, 1);
      expect(monday.current, 1);
      expect(progressFor(versions, history, date(19)).current, 0);
    },
  );
  test('same-day progress replaces a single log and zero removes it', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final id = await db
        .into(db.habits)
        .insert(HabitsCompanion.insert(name: 'Run'));
    final store = HabitStore(db);
    final now = DateTime.now();
    await store.record(id, now, 3);
    await store.record(id, now, 8);
    expect((await db.select(db.habitLogs).getSingle()).amount, 8);
    await store.record(id, now, 0, skip: true);
    expect((await db.select(db.habitLogs).getSingle()).skipped, true);
    await store.record(id, now, 0);
    expect(await db.select(db.habitLogs).get(), isEmpty);
    await expectLater(
      store.record(id, now.add(const Duration(days: 2)), 1),
      throwsArgumentError,
    );
  });
}
