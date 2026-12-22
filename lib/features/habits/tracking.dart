import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/database.dart';
import '../../core/storage/repositories.dart';
import 'habit_store.dart';

final historyProvider = StreamProvider((ref) {
  final db = ref.watch(databaseProvider);
  return db
      .customSelect('SELECT 1', readsFrom: {db.habitSchedules, db.habitLogs})
      .watch()
      .asyncMap((_) async {
        final schedules = <int, List<HabitSchedule>>{};
        final logs = <int, Map<String, HabitLog>>{};
        for (final s in await db.select(db.habitSchedules).get()) {
          (schedules[s.habitId] ??= []).add(s);
        }
        for (final list in schedules.values) {
          list.sort((a, b) => a.effectiveDay.compareTo(b.effectiveDay));
        }
        for (final l in await db.select(db.habitLogs).get()) {
          (logs[l.habitId] ??= {})[l.day] = l;
        }
        return (schedules: schedules, logs: logs);
      });
});

class DayProgress {
  final HabitSchedule? schedule;
  final HabitLog? log;
  final int current, best, weekCount;
  final bool scheduled;
  const DayProgress(
    this.schedule,
    this.log,
    this.current,
    this.best,
    this.weekCount,
    this.scheduled,
  );
  int get target => schedule?.dailyTarget ?? 1;
  String get kind => schedule?.goalKind ?? 'check';
  bool get skipped => log?.skipped ?? false;
  int get amount => log?.amount ?? 0;
  bool get done => !skipped && amount >= target;
  bool get weekly => schedule?.weeklyGoal != null;
  bool get due =>
      scheduled &&
      !skipped &&
      (!weekly || weekCount < schedule!.weeklyGoal! || done);
}

// Iterate civil dates, not elapsed 24-hour intervals across daylight saving changes.
DayProgress progressFor(
  List<HabitSchedule> versions,
  Map<String, HabitLog> logs,
  DateTime date, {
  int weekStart = DateTime.monday,
  void Function(DateTime, DayProgress)? onDay,
}) {
  final end = DateTime.utc(date.year, date.month, date.day);
  if (versions.isEmpty ||
      versions.first.effectiveDay.compareTo(dayKey(end)) > 0) {
    return const DayProgress(null, null, 0, 0, 0, false);
  }
  final weekEnd = weekStart == DateTime.sunday
      ? DateTime.saturday
      : DateTime.sunday;
  var current = 0, best = 0, index = 0, count = 0, opportunities = 0;
  var scheduled = false;
  final first = DateTime.parse(versions.first.effectiveDay);
  for (
    var d = DateTime.utc(first.year, first.month, first.day);
    !d.isAfter(end);
    d = d.add(const Duration(days: 1))
  ) {
    final key = dayKey(d);
    if (index + 1 < versions.length &&
        versions[index + 1].effectiveDay == key) {
      final previous = versions[index++];
      if (previous.weeklyGoal != versions[index].weeklyGoal) {
        current = 0;
        count = 0;
        opportunities = 0;
      }
    }
    final s = versions[index];
    final weekly = s.weeklyGoal;
    if (d.weekday == weekStart) {
      count = 0;
      opportunities = 0;
    }
    scheduled = s.weekdays & (1 << (d.weekday - 1)) != 0;
    final log = logs[key];
    final eligible = scheduled && log?.skipped != true;
    final complete = eligible && (log?.amount ?? 0) >= (s.dailyTarget ?? 1);
    if (weekly == null) {
      if (complete) {
        current++;
      } else if (eligible && d != end) {
        current = 0;
      }
    } else {
      if (eligible) opportunities++;
      if (complete) count++;
      if (d.weekday == weekEnd || d == end) {
        if (count >= weekly) {
          current++;
        } else if (d != end && opportunities >= weekly) {
          current = 0;
        }
      }
    }
    if (current > best) best = current;
    onDay?.call(d, DayProgress(s, log, current, best, count, scheduled));
  }
  return DayProgress(
    versions[index],
    logs[dayKey(end)],
    current,
    best,
    count,
    scheduled,
  );
}
