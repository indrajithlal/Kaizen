import 'dart:io';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaizen/core/storage/database.dart';
import 'package:kaizen/core/storage/repositories.dart';

void main() {
  late Directory dir;
  late File file;
  late AppDatabase db;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('kaizen-');
    file = File('${dir.path}/test.sqlite');
    db = AppDatabase(NativeDatabase(file));
  });
  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  test(
    'v6 migration preserves local reminder hours and task deadlines',
    () async {
      final id = await db
          .into(db.habits)
          .insert(HabitsCompanion.insert(name: 'Read'));
      final at = DateTime(2026, 1, 1, 7, 45);
      await db
          .into(db.reminders)
          .insert(
            RemindersCompanion.insert(habitId: Value(id), scheduledAt: at),
          );
      await db
          .into(db.tasks)
          .insert(TasksCompanion.insert(title: 'Buy', dueAt: Value(at)));
      await db.customStatement(
        'ALTER TABLE reminders DROP COLUMN local_minutes',
      );
      await db.customStatement('ALTER TABLE tasks DROP COLUMN notify_at_due');
      await db.customStatement('PRAGMA user_version = 6');
      await db.close();
      db = AppDatabase(NativeDatabase(file));
      expect((await db.select(db.reminders).getSingle()).localMinutes, 465);
      final task = await db.select(db.tasks).getSingle();
      expect(task.dueAt, at);
      expect(task.notifyAtDue, true);
    },
  );
  test('v5 upgrade preserves whole-second paused timers', () async {
    await db
        .into(db.timerSessions)
        .insert(
          TimerSessionsCompanion.insert(
            durationSeconds: 90,
            remainingSeconds: const Value(30),
            status: 'paused',
          ),
        );
    await db.customStatement(
      'ALTER TABLE timer_sessions DROP COLUMN subsecond_millis',
    );
    await db.customStatement('ALTER TABLE reminders DROP COLUMN local_minutes');
    await db.customStatement('ALTER TABLE tasks DROP COLUMN notify_at_due');
    await db.customStatement('PRAGMA user_version = 5');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    final timer = await db.select(db.timerSessions).getSingle();
    expect(timer.subsecondMillis, 0);
    expect(timer.remainingSeconds, 30);
  });
  test('v4 upgrade preserves plain notes and initializes checklists', () async {
    await db
        .into(db.notes)
        .insert(
          NotesCompanion.insert(title: 'Travel', body: const Value('Maps')),
        );
    await db.customStatement('ALTER TABLE notes DROP COLUMN checklist');
    await db.customStatement(
      'ALTER TABLE timer_sessions DROP COLUMN subsecond_millis',
    );
    await db.customStatement('ALTER TABLE reminders DROP COLUMN local_minutes');
    await db.customStatement('ALTER TABLE tasks DROP COLUMN notify_at_due');
    await db.customStatement('PRAGMA user_version = 4');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    final note = await db.select(db.notes).getSingle();
    expect(note.body, 'Maps');
    expect(note.checklist, '[]');
  });
  test('v3 upgrade preserves existing tasks and their subtasks', () async {
    final id = await db
        .into(db.tasks)
        .insert(TasksCompanion.insert(title: 'Pack'));
    await db
        .into(db.subtasks)
        .insert(SubtasksCompanion.insert(taskId: id, title: 'Passport'));
    await db.customStatement('ALTER TABLE tasks DROP COLUMN previous_id');
    await db.customStatement('ALTER TABLE notes DROP COLUMN checklist');
    await db.customStatement(
      'ALTER TABLE timer_sessions DROP COLUMN subsecond_millis',
    );
    await db.customStatement('ALTER TABLE reminders DROP COLUMN local_minutes');
    await db.customStatement('ALTER TABLE tasks DROP COLUMN notify_at_due');
    await db.customStatement('PRAGMA user_version = 3');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    final task = await db.select(db.tasks).getSingle();
    expect(task.previousId, isNull);
    expect(task.title, 'Pack');
    expect((await db.select(db.subtasks).getSingle()).taskId, task.id);
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
  });
  test(
    'habit history and preference updates survive reopening SQLite',
    () async {
      final scope = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(scope.dispose);
      final habits = scope.read(habitsProvider);
      final id = await habits.add(HabitsCompanion.insert(name: 'Run'));
      await habits.update(id, const HabitsCompanion(name: Value('Walk')));
      expect((await habits.watchAll().first).single.name, 'Walk');
      await scope
          .read(habitSchedulesProvider)
          .add(
            HabitSchedulesCompanion.insert(
              habitId: id,
              effectiveDay: '2026-12-01',
            ),
          );
      final logs = scope.read(habitLogsProvider);
      final log = HabitLogsCompanion.insert(
        habitId: id,
        day: '2026-12-02',
        amount: 1,
      );
      await logs.add(log);
      await expectLater(logs.add(log), throwsA(isA<Exception>()));
      final prefs = scope.read(settingsProvider);
      await prefs.set(PreferenceKey.haptics, 'false');
      await prefs.set(PreferenceKey.haptics, 'true');
      await db.close();
      db = AppDatabase(NativeDatabase(file));
      expect((await db.select(db.habits).getSingle()).name, 'Walk');
      expect((await db.select(db.habitLogs).getSingle()).amount, 1);
      expect(
        await SettingsRepository(db).watch(PreferenceKey.haptics).first,
        'true',
      );
      await Repository(db, db.habits).remove(id);
      expect(await db.select(db.habitLogs).get(), isEmpty);
      expect(await db.select(db.habitSchedules).get(), isEmpty);
    },
  );

  test('v2 upgrade carries existing goals into schedule history', () async {
    final id = await db
        .into(db.habits)
        .insert(
          HabitsCompanion.insert(
            name: 'Focus',
            kind: const Value('duration'),
            target: const Value(15),
          ),
        );
    await db
        .into(db.habitSchedules)
        .insert(
          HabitSchedulesCompanion.insert(
            habitId: id,
            effectiveDay: '2026-01-01',
          ),
        );
    await db.customStatement(
      'ALTER TABLE habit_schedules DROP COLUMN daily_target',
    );
    await db.customStatement(
      'ALTER TABLE habit_schedules DROP COLUMN goal_kind',
    );
    await db.customStatement('ALTER TABLE tasks DROP COLUMN previous_id');
    await db.customStatement('ALTER TABLE notes DROP COLUMN checklist');
    await db.customStatement(
      'ALTER TABLE timer_sessions DROP COLUMN subsecond_millis',
    );
    await db.customStatement('ALTER TABLE reminders DROP COLUMN local_minutes');
    await db.customStatement('ALTER TABLE tasks DROP COLUMN notify_at_due');
    await db.customStatement('PRAGMA user_version = 2');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    final version = await db.select(db.habitSchedules).getSingle();
    expect(version.dailyTarget, 15);
    expect(version.goalKind, 'duration');
  });
  test('v1 migration preserves notes and adds preferences', () async {
    await db.into(db.notes).insert(NotesCompanion.insert(title: 'Keep me'));
    await db.customStatement('DROP TABLE preferences');
    await db.customStatement(
      'ALTER TABLE habit_schedules DROP COLUMN daily_target',
    );
    await db.customStatement(
      'ALTER TABLE habit_schedules DROP COLUMN goal_kind',
    );
    await db.customStatement('ALTER TABLE tasks DROP COLUMN previous_id');
    await db.customStatement('ALTER TABLE notes DROP COLUMN checklist');
    await db.customStatement(
      'ALTER TABLE timer_sessions DROP COLUMN subsecond_millis',
    );
    await db.customStatement('ALTER TABLE reminders DROP COLUMN local_minutes');
    await db.customStatement('ALTER TABLE tasks DROP COLUMN notify_at_due');
    await db.customStatement('PRAGMA user_version = 1');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    expect((await db.select(db.notes).getSingle()).title, 'Keep me');
    expect(await db.select(db.preferences).get(), isEmpty);
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
  });

  test(
    'removing a list keeps tasks and removing tasks clears dependents',
    () async {
      final lists = Repository(db, db.taskLists);
      final tasks = Repository(db, db.tasks);
      final list = await lists.add(TaskListsCompanion.insert(name: 'Home'));
      final id = await tasks.add(
        TasksCompanion.insert(title: 'Clean', listId: Value(list)),
      );
      await db
          .into(db.subtasks)
          .insert(SubtasksCompanion.insert(title: 'Dust', taskId: id));
      await db
          .into(db.reminders)
          .insert(
            RemindersCompanion.insert(
              taskId: Value(id),
              scheduledAt: DateTime.now(),
            ),
          );
      await lists.remove(list);
      expect((await tasks.find(id))!.listId, isNull);
      await tasks.remove(id);
      expect(await db.select(db.subtasks).get(), isEmpty);
      expect(await db.select(db.reminders).get(), isEmpty);
    },
  );
}
