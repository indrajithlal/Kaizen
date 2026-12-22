import 'dart:convert';
import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaizen/core/storage/database.dart';
import 'package:kaizen/core/storage/repositories.dart';
import 'package:kaizen/features/habits/analytics.dart';
import 'package:kaizen/features/habits/habit_store.dart';
import 'package:kaizen/features/habits/tracking.dart';
import 'package:kaizen/features/reminders/planner.dart';
import 'package:kaizen/features/settings/archives_page.dart';
import 'package:kaizen/features/settings/backup.dart';
import 'package:kaizen/features/settings/settings_page.dart';
import 'package:kaizen/features/timer/sleep_access.dart';
import 'package:kaizen/main.dart';

class FakeSleepBridge extends SleepBridge {
  int cancels = 0;
  @override
  Future<SleepAccess> call(String method, [Object? args]) async {
    if (method == 'cancel') cancels++;
    return const SleepAccess();
  }
}

class FakeBackupBridge extends BackupBridge {
  FakeBackupBridge({this.openResult, this.saveResult = true});
  String? savedFilename;
  String? savedContent;
  String? openResult;
  bool saveResult;

  @override
  Future<bool> saveFile(String filename, String content) async {
    savedFilename = filename;
    savedContent = content;
    return saveResult;
  }

  @override
  Future<String?> openFile() async => openResult;
}

AppDatabase _memoryDb() => AppDatabase(
  DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true),
);

void main() {
  test('backup exports and restores all tables including FK links', () async {
    final db = _memoryDb();
    addTearDown(db.close);
    final service = BackupService(db);

    final habitId = await db
        .into(db.habits)
        .insert(
          HabitsCompanion.insert(
            name: 'Read',
            description: const Value('20 pages'),
            kind: const Value('count'),
            target: const Value(20),
            color: const Value(0xff88c0d0),
            icon: const Value('Read'),
          ),
        );
    await db
        .into(db.habitSchedules)
        .insert(
          HabitSchedulesCompanion.insert(
            habitId: habitId,
            effectiveDay: '2026-01-01',
            weekdays: const Value(127),
            dailyTarget: const Value(20),
            goalKind: const Value('count'),
          ),
        );
    await db
        .into(db.habitLogs)
        .insert(
          HabitLogsCompanion.insert(
            habitId: habitId,
            day: '2026-01-02',
            amount: 20,
          ),
        );
    final listId = await db
        .into(db.taskLists)
        .insert(TaskListsCompanion.insert(name: 'Home'));
    final due = DateTime.utc(2026, 2, 1, 9, 30);
    // Insert child task with higher ID referencing earlier task ID, then reverse in JSON.
    final firstTaskId = await db
        .into(db.tasks)
        .insert(
          TasksCompanion.insert(
            title: 'Pay rent',
            listId: Value(listId),
            dueAt: Value(due),
            recurrence: const Value('Monthly'),
            completed: const Value(true),
          ),
        );
    final secondTaskId = await db
        .into(db.tasks)
        .insert(
          TasksCompanion.insert(
            title: 'Pay rent',
            previousId: Value(firstTaskId),
            listId: Value(listId),
            dueAt: Value(DateTime.utc(2026, 3, 1, 9, 30)),
            notifyAtDue: const Value(false),
            recurrence: const Value('Monthly'),
          ),
        );
    await db
        .into(db.subtasks)
        .insert(
          SubtasksCompanion.insert(taskId: secondTaskId, title: 'Send email'),
        );
    final noteId = await db
        .into(db.notes)
        .insert(
          NotesCompanion.insert(
            title: 'Packing',
            body: const Value('Weekend trip'),
            checklist: const Value('[{"text":"Charger","done":true}]'),
            pinned: const Value(true),
          ),
        );
    final tagId = await db
        .into(db.tags)
        .insert(TagsCompanion.insert(name: 'travel'));
    await db
        .into(db.noteTags)
        .insert(NoteTagsCompanion.insert(noteId: noteId, tagId: tagId));
    await db
        .into(db.timerSessions)
        .insert(
          TimerSessionsCompanion.insert(
            durationSeconds: 300,
            remainingSeconds: const Value(120),
            subsecondMillis: const Value(450),
            status: 'paused',
          ),
        );
    await db
        .into(db.reminders)
        .insert(
          RemindersCompanion.insert(
            habitId: Value(habitId),
            scheduledAt: due,
            localMinutes: const Value(480),
            recurrence: const Value('habit'),
          ),
        );
    await SettingsRepository(db).set(PreferenceKey.weekStart, 'sunday');

    final raw = await service.exportJson(now: DateTime.utc(2026, 12, 22));
    // Reverse tasks array so the child referencing previousId appears first.
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final tables = decoded['tables'] as Map<String, dynamic>;
    tables['tasks'] = (tables['tasks'] as List).reversed.toList();
    final shuffled = jsonEncode(decoded);

    await service.resetAll();
    expect(await db.select(db.habits).get(), isEmpty);
    expect(await db.select(db.tasks).get(), isEmpty);
    expect(await db.select(db.notes).get(), isEmpty);
    expect(await db.select(db.preferences).get(), isEmpty);

    final preview = service.parseAndValidate(shuffled);
    expect(preview.summary.habits, 1);
    expect(preview.summary.tasks, 2);
    expect(preview.summary.notes, 1);
    await service.restore(preview);

    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    expect((await db.select(db.habits).getSingle()).name, 'Read');
    expect((await db.select(db.habitLogs).getSingle()).amount, 20);
    final tasks = await db.select(db.tasks).get();
    expect(
      tasks.singleWhere((t) => t.id == secondTaskId).previousId,
      firstTaskId,
    );
    expect(tasks.singleWhere((t) => t.id == secondTaskId).notifyAtDue, false);
    expect((await db.select(db.subtasks).getSingle()).title, 'Send email');
    expect((await db.select(db.notes).getSingle()).pinned, true);
    expect((await db.select(db.tags).getSingle()).name, 'travel');
    expect((await db.select(db.timerSessions).getSingle()).subsecondMillis, 450);
    expect((await db.select(db.reminders).getSingle()).localMinutes, 480);
    expect(
      await SettingsRepository(db).watch(PreferenceKey.weekStart).first,
      'sunday',
    );
  });

  test('backup rejects invalid payloads without altering existing data', () async {
    final db = _memoryDb();
    addTearDown(db.close);
    final service = BackupService(db);
    await db.into(db.habits).insert(HabitsCompanion.insert(name: 'Keep'));

    for (final bad in [
      '{not json',
      jsonEncode({'app': 'other', 'formatVersion': 1, 'schemaVersion': 7, 'tables': {}}),
      jsonEncode({'app': 'kaizen', 'formatVersion': 9, 'schemaVersion': 7, 'tables': {}}),
      jsonEncode({'app': 'kaizen', 'formatVersion': 1, 'schemaVersion': 99, 'tables': {}}),
      jsonEncode({
        'app': 'kaizen',
        'formatVersion': 1,
        'schemaVersion': 7,
        'tables': {
          'reminders': [
            {'id': 1, 'taskId': 1, 'habitId': 1, 'scheduledAt': '2026-01-01T00:00:00Z'},
          ],
        },
      }),
      jsonEncode({
        'app': 'kaizen',
        'formatVersion': 1,
        'schemaVersion': 7,
        'tables': {
          'habits': [
            {'id': 1, 'name': 'A'},
            {'id': 1, 'name': 'Dup'},
          ],
        },
      }),
      jsonEncode({
        'app': 'kaizen',
        'formatVersion': 1,
        'schemaVersion': 7,
        'tables': {
          'habitLogs': [
            {'id': 1, 'habitId': 1, 'day': '2026-01-01', 'amount': -5},
          ],
        },
      }),
    ]) {
      expect(() => service.parseAndValidate(bad), throwsA(isA<BackupException>()));
    }

    // Broken foreign key must roll back atomically inside restore().
    final brokenFk = service.parseAndValidate(
      jsonEncode({
        'app': 'kaizen',
        'formatVersion': 1,
        'schemaVersion': 7,
        'tables': {
          'habitLogs': [
            {'id': 1, 'habitId': 999, 'day': '2026-01-01', 'amount': 1},
          ],
        },
      }),
    );
    await expectLater(service.restore(brokenFk), throwsA(isA<BackupException>()));
    expect((await db.select(db.habits).getSingle()).name, 'Keep');
  });

  test('week start Sunday resets weekly streaks and scores on Sunday', () {
    // 2026-01-04 is Sunday, 2026-01-05 is Monday, 2026-01-10 is Saturday.
    final schedules = [
      const HabitSchedule(
        id: 1,
        habitId: 1,
        effectiveDay: '2026-01-04',
        weekdays: 127,
        weeklyGoal: 1,
        dailyTarget: 1,
        goalKind: 'check',
      ),
    ];
    final logs = {
      '2026-01-04': const HabitLog(
        id: 1,
        habitId: 1,
        day: '2026-01-04',
        amount: 1,
        skipped: false,
      ),
    };
    // Monday Jan 5 is still in the same Sunday–Saturday week, so target is met.
    final sundayMode = progressFor(
      schedules,
      logs,
      DateTime(2026, 1, 5),
      weekStart: DateTime.sunday,
    );
    expect(sundayMode.weekCount, 1);
    expect(sundayMode.due, false);

    // With Monday start, Jan 5 begins a new week.
    final mondayMode = progressFor(
      schedules,
      logs,
      DateTime(2026, 1, 5),
      weekStart: DateTime.monday,
    );
    expect(mondayMode.weekCount, 0);
    expect(mondayMode.due, true);

    expect(
      startOfWeek(DateTime(2026, 1, 5), DateTime.sunday),
      DateTime.utc(2026, 1, 4),
    );
    final report = HabitReport(
      schedules,
      logs,
      DateTime(2026, 1, 10),
      weekStart: DateTime.sunday,
    );
    expect(report.range(DateTime(2026, 1, 4), DateTime(2026, 1, 10)).percent, '100%');
  });

  test('reminder planner respects notifications toggle and Sunday week start', () async {
    final db = _memoryDb();
    addTearDown(db.close);
    final sunday = DateTime(2026, 1, 4, 10); // Sunday
    await HabitStore(db).save(
      name: 'Stretch',
      description: '',
      icon: 'Move',
      color: 0,
      start: sunday,
      days: 127,
      goal: 1,
      reminder: sunday,
    );
    final habitId = (await db.select(db.habits).getSingle()).id;
    await HabitStore(db).record(habitId, sunday, 1);
    final settings = SettingsRepository(db);
    await settings.set(PreferenceKey.weekStart, 'sunday');

    final planner = ReminderPlanner(db);
    // On Sunday after meeting a 1/wk target, next alert waits until next Sunday Jan 11.
    final plan = await planner.plan(sunday);
    expect(plan.next, DateTime(2026, 1, 11, 10).millisecondsSinceEpoch);

    // Turning off notifications suppresses all planned reminders.
    await settings.set(PreferenceKey.notifications, 'false');
    final paused = await planner.plan(sunday);
    expect(paused.next, isNull);
    expect(paused.due, isEmpty);
    expect(paused.active, isEmpty);
  });

  testWidgets('startup screen preference opens configured tab', (tester) async {
    final db = _memoryDb();
    await SettingsRepository(db).set(PreferenceKey.startupTab, 'tasks');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: const KaizenApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No tasks yet'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });

  testWidgets('settings, archives, backup, and reset work on a compact screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final db = _memoryDb();
    final bridge = FakeBackupBridge();
    final sleep = FakeSleepBridge();

    await db
        .into(db.habits)
        .insert(HabitsCompanion.insert(name: 'Old habit', archived: const Value(true)));
    await db
        .into(db.notes)
        .insert(NotesCompanion.insert(title: 'Saved note', archived: const Value(true)));
    await db
        .into(db.notes)
        .insert(
          NotesCompanion.insert(
            title: 'Old note',
            deletedAt: Value(DateTime(2026, 1, 1)),
          ),
        );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          backupBridgeProvider.overrideWithValue(bridge),
          sleepBridgeProvider.overrideWithValue(sleep),
        ],
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> scrollTap(Finder f, {double delta = 200}) async {
      await tester.scrollUntilVisible(f, delta);
      await Scrollable.ensureVisible(tester.element(f), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    // Verify General toggles persist.
    Future<String?> pref(PreferenceKey key) async =>
        (await (db.select(
          db.preferences,
        )..where((p) => p.key.equals(key.name))).getSingleOrNull())?.value;

    await tester.tap(find.text('Startup screen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Notes'));
    await tester.pumpAndSettle();
    expect(await pref(PreferenceKey.startupTab), 'notes');

    await tester.tap(find.text('Week starts on'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sunday'));
    await tester.pumpAndSettle();
    expect(await pref(PreferenceKey.weekStart), 'sunday');

    await tester.tap(find.widgetWithText(SwitchListTile, 'Haptics'));
    await tester.pumpAndSettle();
    expect(await pref(PreferenceKey.haptics), 'false');

    // Switch habit reminder mode.
    await scrollTap(find.text('Habit reminder mode'));
    expect(find.text('Notification only'), findsOneWidget);
    expect(find.text('Alarm notification'), findsWidgets);
    await tester.drag(find.text('Notification only'), const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(find.text('Loud alarm'), findsOneWidget);
    await tester.tap(find.text('Loud alarm'));
    await tester.pumpAndSettle();
    expect(await pref(PreferenceKey.habitReminderMode), 'alarmLoud');

    // Export backup.
    await scrollTap(find.text('Export backup (JSON)'));
    expect(bridge.savedFilename, startsWith('kaizen-backup-'));
    expect(bridge.savedContent, isNotNull);

    // Restore backup with confirmation.
    bridge.openResult = bridge.savedContent;
    await scrollTap(find.text('Restore backup (JSON)'));
    expect(find.text('Restore backup?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
    await tester.pumpAndSettle();
    expect(sleep.cancels, 1);

    // Open Archives page — no Trash tab; restore habit, delete archived note directly.
    await scrollTap(find.text('Archives'), delta: -200);
    expect(find.byType(ArchivesPage), findsOneWidget);
    expect(find.widgetWithText(Tab, 'Trash'), findsNothing);
    expect(find.text('Old habit'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Restore'));
    await tester.pumpAndSettle();
    expect((await db.select(db.habits).getSingle()).archived, false);

    // Delete archived note directly with confirmation (no trash step needed).
    await tester.tap(find.widgetWithText(Tab, 'Notes'));
    await tester.pumpAndSettle();
    expect(find.text('Saved note'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('No archived notes'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    // Confirmed reset requires acknowledging checkbox.
    await scrollTap(find.text('Reset all data'));
    final resetBtn = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Reset'),
    );
    expect(resetBtn.onPressed, isNull);
    final acknowledge = find.text('I understand this cannot be undone');
    await Scrollable.ensureVisible(tester.element(acknowledge), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(acknowledge);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Reset'));
    await tester.pumpAndSettle();
    expect(sleep.cancels, 2);
    expect(await db.select(db.habits).get(), isEmpty);
    expect(await db.select(db.notes).get(), isEmpty);
    expect(await db.select(db.preferences).get(), isEmpty);

    // About section visible.
    await tester.scrollUntilVisible(find.text('Open-source licenses'), 200);
    expect(find.textContaining(appVersion), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await db.close();
  });
}
