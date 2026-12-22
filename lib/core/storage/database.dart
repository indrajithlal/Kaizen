// Drift generates column overrides for self-references in SQL CHECK expressions.
// ignore_for_file: recursive_getters

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

abstract class Entity extends Table {
  IntColumn get id => integer().autoIncrement()();
}

class Habits extends Entity {
  TextColumn get name => text()();
  TextColumn get description => text().withDefault(const Constant(''))();
  IntColumn get color => integer().nullable()();
  TextColumn get icon => text().nullable()();
  TextColumn get kind => text().withDefault(const Constant('check'))();
  IntColumn get target => integer()
      .check(target.isBiggerThanValue(0))
      .withDefault(const Constant(1))();
  IntColumn get position => integer().withDefault(const Constant(0))();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
}

// Day values are local YYYY-MM-DD strings, independent of UTC offsets.
class HabitSchedules extends Entity {
  IntColumn get dailyTarget => integer().nullable()();
  TextColumn get goalKind => text().nullable()();
  IntColumn get habitId =>
      integer().references(Habits, #id, onDelete: KeyAction.cascade)();
  TextColumn get effectiveDay => text()();
  // Bit 0 represents Monday, bit 6 Sunday.
  IntColumn get weekdays => integer()
      .check(weekdays.isBetweenValues(1, 127))
      .withDefault(const Constant(127))();
  IntColumn get weeklyGoal =>
      integer().nullable().check(weeklyGoal.isBetweenValues(1, 7))();
  @override
  List<Set<Column>> get uniqueKeys => [
    {habitId, effectiveDay},
  ];
}

class HabitLogs extends Entity {
  IntColumn get habitId =>
      integer().references(Habits, #id, onDelete: KeyAction.cascade)();
  TextColumn get day => text()();
  IntColumn get amount => integer().check(amount.isBiggerOrEqualValue(0))();
  BoolColumn get skipped => boolean().withDefault(const Constant(false))();
  @override
  List<Set<Column>> get uniqueKeys => [
    {habitId, day},
  ];
}

class TaskLists extends Entity {
  TextColumn get name => text()();
}

class Tasks extends Entity {
  BoolColumn get notifyAtDue => boolean().withDefault(const Constant(true))();
  IntColumn get previousId => integer().nullable().references(
    Tasks,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get listId => integer().nullable().references(
    TaskLists,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get title => text()();
  TextColumn get description => text().nullable()();
  DateTimeColumn get dueAt => dateTime().nullable()();
  TextColumn get recurrence => text().nullable()();
  IntColumn get priority => integer().withDefault(const Constant(0))();
  IntColumn get position => integer().withDefault(const Constant(0))();
  BoolColumn get completed => boolean().withDefault(const Constant(false))();
}

class Subtasks extends Entity {
  IntColumn get taskId =>
      integer().references(Tasks, #id, onDelete: KeyAction.cascade)();
  TextColumn get title => text()();
  BoolColumn get completed => boolean().withDefault(const Constant(false))();
}

class Notes extends Entity {
  TextColumn get checklist => text().withDefault(const Constant('[]'))();
  TextColumn get title => text()();
  TextColumn get body => text().withDefault(const Constant(''))();
  BoolColumn get pinned => boolean().withDefault(const Constant(false))();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
  IntColumn get color => integer().nullable()();
  DateTimeColumn get modifiedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

class Tags extends Entity {
  TextColumn get name => text().unique()();
}

class NoteTags extends Entity {
  IntColumn get noteId =>
      integer().references(Notes, #id, onDelete: KeyAction.cascade)();
  IntColumn get tagId =>
      integer().references(Tags, #id, onDelete: KeyAction.cascade)();
  @override
  List<Set<Column>> get uniqueKeys => [
    {noteId, tagId},
  ];
}

class TimerSessions extends Entity {
  // Drift stores DateTime in whole seconds. Preserve the fraction of the
  // deadline while running or of the remaining duration while paused.
  IntColumn get subsecondMillis => integer().withDefault(const Constant(0))();
  IntColumn get durationSeconds =>
      integer().check(durationSeconds.isBiggerThanValue(0))();
  DateTimeColumn get endsAt => dateTime().nullable()();
  IntColumn get remainingSeconds => integer().nullable()();
  TextColumn get status => text()();
}

class Reminders extends Entity {
  IntColumn get localMinutes => integer().nullable()();
  IntColumn get taskId => integer().nullable().references(
    Tasks,
    #id,
    onDelete: KeyAction.cascade,
  )();
  IntColumn get habitId => integer().nullable().references(
    Habits,
    #id,
    onDelete: KeyAction.cascade,
  )();
  DateTimeColumn get scheduledAt => dateTime()();
  TextColumn get recurrence => text().nullable()();
  @override
  List<String> get customConstraints => [
    'CHECK ((task_id IS NULL) <> (habit_id IS NULL))',
  ];
}

class Preferences extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(
  tables: [
    Habits,
    HabitSchedules,
    HabitLogs,
    TaskLists,
    Tasks,
    Subtasks,
    Notes,
    Tags,
    NoteTags,
    TimerSessions,
    Reminders,
    Preferences,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'kaizen'));

  @override
  int get schemaVersion => 7;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 1 || from >= to || to != 7) {
        throw StateError('Unsupported migration $from -> $to');
      }
      if (from < 2) await m.createTable(preferences);
      if (from < 3) {
        await m.addColumn(habitSchedules, habitSchedules.dailyTarget);
        await m.addColumn(habitSchedules, habitSchedules.goalKind);
        await customStatement(
          "UPDATE habit_schedules SET daily_target = (SELECT target FROM habits WHERE id = habit_id), goal_kind = (SELECT kind FROM habits WHERE id = habit_id)",
        );
      }
      if (from < 4) {
        await m.addColumn(tasks, tasks.previousId);
      }
      if (from < 5) {
        await m.addColumn(notes, notes.checklist);
      }
      if (from < 6) {
        await m.addColumn(timerSessions, timerSessions.subsecondMillis);
      }
      await m.addColumn(tasks, tasks.notifyAtDue);
      await m.addColumn(reminders, reminders.localMinutes);
      for (final r in await select(reminders).get()) {
        if (r.habitId == null) continue;
        final time = r.scheduledAt.toLocal();
        await (update(reminders)..where((t) => t.id.equals(r.id))).write(
          RemindersCompanion(localMinutes: Value(time.hour * 60 + time.minute)),
        );
      }
    },
    beforeOpen: (_) async => customStatement('PRAGMA foreign_keys = ON'),
  );
}
