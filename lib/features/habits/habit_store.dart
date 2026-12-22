import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/database.dart';
import '../../core/storage/repositories.dart';

String dayKey(DateTime date) => date.toIso8601String().substring(0, 10);
typedef Entry = ({Habit habit, HabitSchedule? schedule, DateTime? reminder});
final storeProvider = Provider(
  (ref) => HabitStore(ref.watch(databaseProvider)),
);
final entriesProvider = StreamProvider(
  (ref) => ref.watch(storeProvider).watch(),
);

DateTime? reminderTime(Reminder? row) {
  if (row == null) return null;
  final minutes = row.localMinutes;
  if (minutes == null) return row.scheduledAt;
  return DateTime(2000, 1, 1, minutes ~/ 60, minutes % 60);
}

class HabitStore {
  HabitStore(this.db);
  final AppDatabase db;

  Stream<List<Entry>> watch() {
    final h = db.habits, s = db.habitSchedules, r = db.reminders;
    final query =
        db.select(h).join([
          leftOuterJoin(s, s.habitId.equalsExp(h.id)),
          leftOuterJoin(r, r.habitId.equalsExp(h.id)),
        ])..orderBy([
          OrderingTerm.asc(h.position),
          OrderingTerm.asc(h.id),
          OrderingTerm.desc(s.effectiveDay),
        ]);
    return query.watch().map((rows) {
      final entries = <int, Entry>{};
      for (final row in rows) {
        final habit = row.readTable(h);
        entries.putIfAbsent(
          habit.id,
          () => (
            habit: habit,
            schedule: row.readTableOrNull(s),
            reminder: reminderTime(row.readTableOrNull(r)),
          ),
        );
      }
      return entries.values.toList();
    });
  }

  Future<void> save({
    Entry? original,
    required String name,
    required String description,
    required String icon,
    required int color,
    required DateTime start,
    required int days,
    int? goal,
    String kind = 'check',
    int target = 1,
    DateTime? reminder,
  }) => db.transaction(() async {
    final data = HabitsCompanion.insert(
      name: name,
      kind: Value(kind),
      target: Value(target),
      description: Value(description),
      icon: Value(icon),
      color: Value(color),
    );
    late final int id;
    if (original == null) {
      final last =
          await (db.select(db.habits)
                ..orderBy([(h) => OrderingTerm.desc(h.position)])
                ..limit(1))
              .getSingleOrNull();
      id = await db
          .into(db.habits)
          .insert(data.copyWith(position: Value((last?.position ?? -1) + 1)));
    } else {
      id = original.habit.id;
      await (db.update(db.habits)..where((h) => h.id.equals(id))).write(data);
    }
    final old = original?.schedule;
    final date = dayKey(start);
    final today = dayKey(DateTime.now());
    if (old == null ||
        old.dailyTarget != target ||
        old.goalKind != kind ||
        old.weekdays != days ||
        old.weeklyGoal != goal ||
        (old.effectiveDay.compareTo(today) >= 0 && old.effectiveDay != date)) {
      final schedule = HabitSchedulesCompanion.insert(
        habitId: id,
        effectiveDay: date,
        dailyTarget: Value(target),
        goalKind: Value(kind),
        weekdays: Value(days),
        weeklyGoal: Value(goal),
      );
      if (old != null && old.effectiveDay.compareTo(today) >= 0) {
        await (db.update(
          db.habitSchedules,
        )..where((s) => s.id.equals(old.id))).write(schedule);
      } else {
        await db.into(db.habitSchedules).insert(schedule);
      }
    }
    await (db.delete(db.reminders)..where((r) => r.habitId.equals(id))).go();
    if (reminder != null) {
      await db
          .into(db.reminders)
          .insert(
            RemindersCompanion.insert(
              habitId: Value(id),
              scheduledAt: reminder,
              localMinutes: Value(reminder.hour * 60 + reminder.minute),
              recurrence: const Value('habit'),
            ),
          );
    }
  });

  Future<void> record(
    int id,
    DateTime date,
    int amount, {
    bool skip = false,
  }) async {
    final day = dayKey(date);
    if (day.compareTo(dayKey(DateTime.now())) > 0 || amount < 0) {
      throw ArgumentError('Invalid progress');
    }
    final logs = db.habitLogs;
    if (amount == 0 && !skip) {
      await (db.delete(
        logs,
      )..where((l) => l.habitId.equals(id) & l.day.equals(day))).go();
      return;
    }
    final row = HabitLogsCompanion.insert(
      habitId: id,
      day: day,
      amount: skip ? 0 : amount,
      skipped: Value(skip),
    );
    await db
        .into(logs)
        .insert(
          row,
          onConflict: DoUpdate((_) => row, target: [logs.habitId, logs.day]),
        );
  }

  Future<void> reorder(List<Entry> entries) => db.transaction(() async {
    for (final (index, item) in entries.indexed) {
      await (db.update(db.habits)..where((h) => h.id.equals(item.habit.id)))
          .write(HabitsCompanion(position: Value(index)));
    }
  });
}
