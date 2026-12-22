import 'package:drift/drift.dart';
import '../../core/storage/database.dart';
import '../../core/storage/repositories.dart';
import '../habits/habit_store.dart';
import '../habits/tracking.dart';
import '../settings/preferences.dart';
import '../tasks/task_store.dart';

class ReminderPlan {
  int? next;
  bool nextIsHabit = false;
  HabitReminderMode habitReminderMode = HabitReminderMode.alarmNotification;
  final due = <Map<String, Object>>[];
  final active = <String>[];

  void include(DateTime now, DateTime at, String key, String title) {
    if (at.isAfter(now)) {
      final ms = at.millisecondsSinceEpoch;
      if (next == null || ms < next!) {
        next = ms;
        nextIsHabit = key.startsWith('habit:');
      } else if (ms == next && key.startsWith('habit:')) {
        nextIsHabit = true;
      }
    } else {
      active.add(key);
      // Avoid flooding the user with old deadlines after installing or rebooting.
      if (now.difference(at) < const Duration(hours: 1)) {
        due.add({
          'key': key,
          'title': title,
          'time': at.millisecondsSinceEpoch,
        });
      }
    }
  }

  Map<String, Object?> toMap() => {
    'next': next,
    'nextIsHabit': nextIsHabit,
    'habitReminderMode': habitReminderMode.name,
    'due': due,
    'active': active,
  };
}

class ReminderPlanner {
  final AppDatabase db;
  ReminderPlanner(this.db);

  Future<ReminderPlan> plan(DateTime now, {String? complete}) => db.transaction(
    () async {
      final plan = ReminderPlan();
      final prefs = {
        for (final p in await db.select(db.preferences).get()) p.key: p.value,
      };
      if (prefs[PreferenceKey.notifications.name] == 'false') return plan;
      plan.habitReminderMode = HabitReminderMode.parse(
        prefs[PreferenceKey.habitReminderMode.name],
      );
      final weekStart = parseWeekStart(prefs[PreferenceKey.weekStart.name]);
      final tasks =
          await (db.select(db.tasks)..where(
                (t) => t.completed.not() & t.notifyAtDue & t.dueAt.isNotNull(),
              ))
              .get();
      for (final task in tasks) {
        final deadline = task.dueAt!;
        final key = 'task:${task.id}:${deadline.millisecondsSinceEpoch}';
        if (complete == key && !deadline.isAfter(now)) {
          await TaskStore(db).toggle(task);
          return planAfterAction(now);
        }
        plan.include(now, deadline, key, task.title);
      }
      final habits = db.habits, reminders = db.reminders;
      final rows = await (db.select(habits).join([
        innerJoin(reminders, reminders.habitId.equalsExp(habits.id)),
      ])..where(habits.archived.not())).get();
      if (rows.isEmpty) return plan;
      final versions = <int, List<HabitSchedule>>{};
      for (final s in await (db.select(
        db.habitSchedules,
      )..orderBy([(s) => OrderingTerm.asc(s.effectiveDay)])).get()) {
        (versions[s.habitId] ??= []).add(s);
      }
      final logs = <int, Map<String, HabitLog>>{};
      final weekOffset = (now.weekday - weekStart + 7) % 7;
      final weekFirst = DateTime(now.year, now.month, now.day - weekOffset);
      for (final l in await (db.select(
        db.habitLogs,
      )..where((l) => l.day.isBiggerOrEqualValue(dayKey(weekFirst)))).get()) {
        (logs[l.habitId] ??= {})[l.day] = l;
      }
      for (final row in rows) {
        final h = row.readTable(habits);
        final reminder = row.readTable(reminders);
        final clock = reminderTime(reminder)!;
        final schedules = versions[h.id];
        if (schedules == null || schedules.isEmpty) continue;
        final last = schedules.last;
        final first = DateTime.parse(schedules.first.effectiveDay);
        final today = DateTime(now.year, now.month, now.day);
        final start = first.isAfter(today) ? first : today;
        final history = logs[h.id] ?? {};
        final progress = progressFor(
          schedules,
          history,
          now,
          weekStart: weekStart,
        );
        // At most one week to the next matching day, plus any remaining
        // days in a week whose target is already met.
        for (int i = 0; i < 14; i++) {
          final d = DateTime(start.year, start.month, start.day + i);
          final date = dayKey(d);
          final schedule = schedules.lastWhere(
            (s) => s.effectiveDay.compareTo(date) <= 0,
            orElse: () => last,
          );
          if ((schedule.weekdays & (1 << (d.weekday - 1))) == 0) continue;
          if (schedule.weeklyGoal != null &&
              progress.weekCount >= schedule.weeklyGoal! &&
              d.isBefore(
                DateTime(weekFirst.year, weekFirst.month, weekFirst.day + 7),
              )) {
            continue;
          }
          final log = history[date];
          final target = schedule.dailyTarget ?? h.target;
          if (log != null && (log.skipped || log.amount >= target)) continue;
          final at = DateTime(d.year, d.month, d.day, clock.hour, clock.minute);
          final key = 'habit:${h.id}:${reminder.id}:$date';
          if (complete == key && !at.isAfter(now)) {
            await HabitStore(db).record(h.id, d, target);
            return planAfterAction(now);
          }
          plan.include(now, at, key, h.name);
          if (at.isAfter(now)) break;
        }
      }
      return plan;
    },
  );

  Future<ReminderPlan> planAfterAction(DateTime now) => plan(now);
}
