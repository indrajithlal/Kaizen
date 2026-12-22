import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/database.dart';
import '../../core/storage/repositories.dart';

const backupAppId = 'kaizen';
const backupFormatVersion = 1;
const backupSchemaVersion = 7;

final backupServiceProvider = Provider(
  (ref) => BackupService(ref.watch(databaseProvider)),
);
final backupBridgeProvider = Provider((ref) => const BackupBridge());

class BackupException implements Exception {
  const BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

class BackupBridge {
  const BackupBridge();
  static const channel = MethodChannel('kaizen/backup');

  /// Opens Android's Save dialog. Returns true if saved, false if cancelled.
  Future<bool> saveFile(String filename, String content) async =>
      await channel.invokeMethod<bool>('save', {
        'filename': filename,
        'content': content,
      }) ??
      false;

  /// Opens Android's Open dialog. Returns file contents, or null if cancelled.
  Future<String?> openFile() => channel.invokeMethod<String>('open');
}

class BackupSummary {
  const BackupSummary({
    required this.exportedAt,
    required this.habits,
    required this.habitLogs,
    required this.tasks,
    required this.notes,
    required this.taskLists,
    required this.timerSessions,
    required this.reminders,
    required this.preferences,
  });

  final DateTime? exportedAt;
  final int habits;
  final int habitLogs;
  final int tasks;
  final int notes;
  final int taskLists;
  final int timerSessions;
  final int reminders;
  final int preferences;
}

class BackupPreview {
  const BackupPreview({
    required this.summary,
    required this.habits,
    required this.habitSchedules,
    required this.habitLogs,
    required this.taskLists,
    required this.tasks,
    required this.taskPreviousIds,
    required this.subtasks,
    required this.notes,
    required this.tags,
    required this.noteTags,
    required this.timerSessions,
    required this.reminders,
    required this.preferences,
  });

  final BackupSummary summary;
  final List<HabitsCompanion> habits;
  final List<HabitSchedulesCompanion> habitSchedules;
  final List<HabitLogsCompanion> habitLogs;
  final List<TaskListsCompanion> taskLists;
  final List<TasksCompanion> tasks;
  final Map<int, int> taskPreviousIds;
  final List<SubtasksCompanion> subtasks;
  final List<NotesCompanion> notes;
  final List<TagsCompanion> tags;
  final List<NoteTagsCompanion> noteTags;
  final List<TimerSessionsCompanion> timerSessions;
  final List<RemindersCompanion> reminders;
  final List<PreferencesCompanion> preferences;
}

String backupFileName(DateTime now) {
  final y = now.year.toString().padLeft(4, '0');
  final m = now.month.toString().padLeft(2, '0');
  final d = now.day.toString().padLeft(2, '0');
  return 'kaizen-backup-$y-$m-$d.json';
}

class BackupService {
  const BackupService(this.db);
  final AppDatabase db;

  Future<String> exportJson({DateTime? now}) async {
    final timestamp = (now ?? DateTime.now()).toUtc();
    final data = await db.transaction(() async {
      final habits = await db.select(db.habits).get();
      final habitSchedules = await db.select(db.habitSchedules).get();
      final habitLogs = await db.select(db.habitLogs).get();
      final taskLists = await db.select(db.taskLists).get();
      final tasks = await db.select(db.tasks).get();
      final subtasks = await db.select(db.subtasks).get();
      final notes = await db.select(db.notes).get();
      final tags = await db.select(db.tags).get();
      final noteTags = await db.select(db.noteTags).get();
      final timerSessions = await db.select(db.timerSessions).get();
      final reminders = await db.select(db.reminders).get();
      final preferences = await db.select(db.preferences).get();

      return {
        'app': backupAppId,
        'formatVersion': backupFormatVersion,
        'schemaVersion': backupSchemaVersion,
        'exportedAt': timestamp.toIso8601String(),
        'tables': {
          'habits': [
            for (final h in habits)
              {
                'id': h.id,
                'name': h.name,
                'description': h.description,
                'color': h.color,
                'icon': h.icon,
                'kind': h.kind,
                'target': h.target,
                'position': h.position,
                'archived': h.archived,
              },
          ],
          'habitSchedules': [
            for (final s in habitSchedules)
              {
                'id': s.id,
                'habitId': s.habitId,
                'effectiveDay': s.effectiveDay,
                'weekdays': s.weekdays,
                'weeklyGoal': s.weeklyGoal,
                'dailyTarget': s.dailyTarget,
                'goalKind': s.goalKind,
              },
          ],
          'habitLogs': [
            for (final l in habitLogs)
              {
                'id': l.id,
                'habitId': l.habitId,
                'day': l.day,
                'amount': l.amount,
                'skipped': l.skipped,
              },
          ],
          'taskLists': [
            for (final l in taskLists) {'id': l.id, 'name': l.name},
          ],
          'tasks': [
            for (final t in tasks)
              {
                'id': t.id,
                'previousId': t.previousId,
                'listId': t.listId,
                'title': t.title,
                'description': t.description,
                'dueAt': t.dueAt?.toUtc().toIso8601String(),
                'notifyAtDue': t.notifyAtDue,
                'recurrence': t.recurrence,
                'priority': t.priority,
                'position': t.position,
                'completed': t.completed,
              },
          ],
          'subtasks': [
            for (final s in subtasks)
              {
                'id': s.id,
                'taskId': s.taskId,
                'title': s.title,
                'completed': s.completed,
              },
          ],
          'notes': [
            for (final n in notes)
              {
                'id': n.id,
                'title': n.title,
                'body': n.body,
                'checklist': n.checklist,
                'pinned': n.pinned,
                'archived': n.archived,
                'color': n.color,
                'modifiedAt': n.modifiedAt.toUtc().toIso8601String(),
                'deletedAt': n.deletedAt?.toUtc().toIso8601String(),
              },
          ],
          'tags': [
            for (final t in tags) {'id': t.id, 'name': t.name},
          ],
          'noteTags': [
            for (final nt in noteTags)
              {'id': nt.id, 'noteId': nt.noteId, 'tagId': nt.tagId},
          ],
          'timerSessions': [
            for (final s in timerSessions)
              {
                'id': s.id,
                'durationSeconds': s.durationSeconds,
                'endsAt': s.endsAt?.toUtc().toIso8601String(),
                'remainingSeconds': s.remainingSeconds,
                'subsecondMillis': s.subsecondMillis,
                'status': s.status,
              },
          ],
          'reminders': [
            for (final r in reminders)
              {
                'id': r.id,
                'taskId': r.taskId,
                'habitId': r.habitId,
                'scheduledAt': r.scheduledAt.toUtc().toIso8601String(),
                'localMinutes': r.localMinutes,
                'recurrence': r.recurrence,
              },
          ],
          'preferences': [
            for (final p in preferences) {'key': p.key, 'value': p.value},
          ],
        },
      };
    });
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  BackupPreview parseAndValidate(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const BackupException('This file is not valid JSON.');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const BackupException('Invalid backup format.');
    }
    if (decoded['app'] != backupAppId) {
      throw const BackupException('This file is not a Kaizen backup.');
    }
    final format = decoded['formatVersion'];
    if (format != backupFormatVersion) {
      throw BackupException('Unsupported backup format version: $format.');
    }
    final schema = decoded['schemaVersion'];
    if (schema is! int || schema < 1 || schema > backupSchemaVersion) {
      throw BackupException('Unsupported backup schema version: $schema.');
    }
    DateTime? exportedAt;
    final exportedRaw = decoded['exportedAt'];
    if (exportedRaw is String) {
      exportedAt = DateTime.tryParse(exportedRaw)?.toLocal();
    }
    final tables = decoded['tables'];
    if (tables is! Map<String, dynamic>) {
      throw const BackupException('Backup is missing table data.');
    }

    List<Map<String, dynamic>> rows(String table) {
      final list = tables[table];
      if (list == null) return const [];
      if (list is! List) {
        throw BackupException('Table "$table" is invalid.');
      }
      return [
        for (final item in list)
          item is Map<String, dynamic>
              ? item
              : throw BackupException('Row in "$table" is invalid.'),
      ];
    }

    int reqInt(Map<String, dynamic> r, String k, String table) {
      final v = r[k];
      if (v is int) return v;
      throw BackupException('Invalid "$k" in "$table".');
    }

    int? optInt(Map<String, dynamic> r, String k, String table) {
      final v = r[k];
      if (v == null) return null;
      if (v is int) return v;
      throw BackupException('Invalid "$k" in "$table".');
    }

    String reqStr(Map<String, dynamic> r, String k, String table) {
      final v = r[k];
      if (v is String) return v;
      throw BackupException('Invalid "$k" in "$table".');
    }

    String? optStr(Map<String, dynamic> r, String k, String table) {
      final v = r[k];
      if (v == null) return null;
      if (v is String) return v;
      throw BackupException('Invalid "$k" in "$table".');
    }

    bool reqBool(Map<String, dynamic> r, String k, String table) {
      final v = r[k];
      if (v is bool) return v;
      throw BackupException('Invalid "$k" in "$table".');
    }

    DateTime reqDate(Map<String, dynamic> r, String k, String table) {
      final v = reqStr(r, k, table);
      final parsed = DateTime.tryParse(v);
      if (parsed == null) throw BackupException('Invalid date "$k" in "$table".');
      return parsed;
    }

    DateTime? optDate(Map<String, dynamic> r, String k, String table) {
      final v = optStr(r, k, table);
      if (v == null) return null;
      final parsed = DateTime.tryParse(v);
      if (parsed == null) throw BackupException('Invalid date "$k" in "$table".');
      return parsed;
    }

    final dayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

    void ensureUnique(Set<int> seen, int id, String table) {
      if (!seen.add(id)) {
        throw BackupException('Duplicate ID $id in "$table".');
      }
    }

    final habitIds = <int>{};
    final habits = <HabitsCompanion>[];
    for (final r in rows('habits')) {
      final id = reqInt(r, 'id', 'habits');
      ensureUnique(habitIds, id, 'habits');
      final target = optInt(r, 'target', 'habits') ?? 1;
      if (target <= 0) {
        throw const BackupException('Habit target must be greater than zero.');
      }
      habits.add(
        HabitsCompanion.insert(
          id: Value(id),
          name: reqStr(r, 'name', 'habits'),
          description: Value(optStr(r, 'description', 'habits') ?? ''),
          color: Value(optInt(r, 'color', 'habits')),
          icon: Value(optStr(r, 'icon', 'habits')),
          kind: Value(optStr(r, 'kind', 'habits') ?? 'check'),
          target: Value(target),
          position: Value(optInt(r, 'position', 'habits') ?? 0),
          archived: Value(r['archived'] == null ? false : reqBool(r, 'archived', 'habits')),
        ),
      );
    }

    final scheduleIds = <int>{};
    final habitSchedules = <HabitSchedulesCompanion>[];
    for (final r in rows('habitSchedules')) {
      final id = reqInt(r, 'id', 'habitSchedules');
      ensureUnique(scheduleIds, id, 'habitSchedules');
      final day = reqStr(r, 'effectiveDay', 'habitSchedules');
      if (!dayPattern.hasMatch(day)) {
        throw BackupException('Invalid schedule day "$day".');
      }
      final weekdays = optInt(r, 'weekdays', 'habitSchedules') ?? 127;
      if (weekdays < 1 || weekdays > 127) {
        throw const BackupException('Habit schedule weekdays out of range.');
      }
      final weeklyGoal = optInt(r, 'weeklyGoal', 'habitSchedules');
      if (weeklyGoal != null && (weeklyGoal < 1 || weeklyGoal > 7)) {
        throw const BackupException('Habit weekly goal out of range.');
      }
      habitSchedules.add(
        HabitSchedulesCompanion.insert(
          id: Value(id),
          habitId: reqInt(r, 'habitId', 'habitSchedules'),
          effectiveDay: day,
          weekdays: Value(weekdays),
          weeklyGoal: Value(weeklyGoal),
          dailyTarget: Value(optInt(r, 'dailyTarget', 'habitSchedules')),
          goalKind: Value(optStr(r, 'goalKind', 'habitSchedules')),
        ),
      );
    }

    final logIds = <int>{};
    final habitLogs = <HabitLogsCompanion>[];
    for (final r in rows('habitLogs')) {
      final id = reqInt(r, 'id', 'habitLogs');
      ensureUnique(logIds, id, 'habitLogs');
      final day = reqStr(r, 'day', 'habitLogs');
      if (!dayPattern.hasMatch(day)) {
        throw BackupException('Invalid habit log day "$day".');
      }
      final amount = reqInt(r, 'amount', 'habitLogs');
      if (amount < 0) {
        throw const BackupException('Habit log amount cannot be negative.');
      }
      habitLogs.add(
        HabitLogsCompanion.insert(
          id: Value(id),
          habitId: reqInt(r, 'habitId', 'habitLogs'),
          day: day,
          amount: amount,
          skipped: Value(r['skipped'] == null ? false : reqBool(r, 'skipped', 'habitLogs')),
        ),
      );
    }

    final listIds = <int>{};
    final taskLists = <TaskListsCompanion>[];
    for (final r in rows('taskLists')) {
      final id = reqInt(r, 'id', 'taskLists');
      ensureUnique(listIds, id, 'taskLists');
      taskLists.add(
        TaskListsCompanion.insert(
          id: Value(id),
          name: reqStr(r, 'name', 'taskLists'),
        ),
      );
    }

    final taskIds = <int>{};
    final tasks = <TasksCompanion>[];
    final taskPreviousIds = <int, int>{};
    for (final r in rows('tasks')) {
      final id = reqInt(r, 'id', 'tasks');
      ensureUnique(taskIds, id, 'tasks');
      final previousId = optInt(r, 'previousId', 'tasks');
      if (previousId != null) taskPreviousIds[id] = previousId;
      tasks.add(
        TasksCompanion.insert(
          id: Value(id),
          previousId: const Value(null),
          listId: Value(optInt(r, 'listId', 'tasks')),
          title: reqStr(r, 'title', 'tasks'),
          description: Value(optStr(r, 'description', 'tasks')),
          dueAt: Value(optDate(r, 'dueAt', 'tasks')),
          notifyAtDue: Value(
            r['notifyAtDue'] == null ? true : reqBool(r, 'notifyAtDue', 'tasks'),
          ),
          recurrence: Value(optStr(r, 'recurrence', 'tasks')),
          priority: Value(optInt(r, 'priority', 'tasks') ?? 0),
          position: Value(optInt(r, 'position', 'tasks') ?? 0),
          completed: Value(
            r['completed'] == null ? false : reqBool(r, 'completed', 'tasks'),
          ),
        ),
      );
    }

    final subtaskIds = <int>{};
    final subtasks = <SubtasksCompanion>[];
    for (final r in rows('subtasks')) {
      final id = reqInt(r, 'id', 'subtasks');
      ensureUnique(subtaskIds, id, 'subtasks');
      subtasks.add(
        SubtasksCompanion.insert(
          id: Value(id),
          taskId: reqInt(r, 'taskId', 'subtasks'),
          title: reqStr(r, 'title', 'subtasks'),
          completed: Value(
            r['completed'] == null ? false : reqBool(r, 'completed', 'subtasks'),
          ),
        ),
      );
    }

    final noteIds = <int>{};
    final notes = <NotesCompanion>[];
    for (final r in rows('notes')) {
      final id = reqInt(r, 'id', 'notes');
      ensureUnique(noteIds, id, 'notes');
      final checklist = optStr(r, 'checklist', 'notes') ?? '[]';
      try {
        final items = jsonDecode(checklist);
        if (items is! List) {
          throw const BackupException('Note checklist must be a list.');
        }
        for (final item in items) {
          if (item is! Map || item['text'] is! String || item['done'] is! bool) {
            throw const BackupException('Note checklist item is invalid.');
          }
        }
      } on FormatException {
        throw const BackupException('Note checklist is invalid JSON.');
      }
      notes.add(
        NotesCompanion.insert(
          id: Value(id),
          title: reqStr(r, 'title', 'notes'),
          body: Value(optStr(r, 'body', 'notes') ?? ''),
          checklist: Value(checklist),
          pinned: Value(r['pinned'] == null ? false : reqBool(r, 'pinned', 'notes')),
          archived: Value(
            r['archived'] == null ? false : reqBool(r, 'archived', 'notes'),
          ),
          color: Value(optInt(r, 'color', 'notes')),
          modifiedAt: Value(reqDate(r, 'modifiedAt', 'notes')),
          deletedAt: Value(optDate(r, 'deletedAt', 'notes')),
        ),
      );
    }

    final tagIds = <int>{};
    final tags = <TagsCompanion>[];
    for (final r in rows('tags')) {
      final id = reqInt(r, 'id', 'tags');
      ensureUnique(tagIds, id, 'tags');
      tags.add(
        TagsCompanion.insert(id: Value(id), name: reqStr(r, 'name', 'tags')),
      );
    }

    final noteTagIds = <int>{};
    final noteTags = <NoteTagsCompanion>[];
    for (final r in rows('noteTags')) {
      final id = reqInt(r, 'id', 'noteTags');
      ensureUnique(noteTagIds, id, 'noteTags');
      noteTags.add(
        NoteTagsCompanion.insert(
          id: Value(id),
          noteId: reqInt(r, 'noteId', 'noteTags'),
          tagId: reqInt(r, 'tagId', 'noteTags'),
        ),
      );
    }

    final timerIds = <int>{};
    final timerSessions = <TimerSessionsCompanion>[];
    for (final r in rows('timerSessions')) {
      final id = reqInt(r, 'id', 'timerSessions');
      ensureUnique(timerIds, id, 'timerSessions');
      final durationSeconds = reqInt(r, 'durationSeconds', 'timerSessions');
      if (durationSeconds <= 0) {
        throw const BackupException('Timer duration must be positive.');
      }
      timerSessions.add(
        TimerSessionsCompanion.insert(
          id: Value(id),
          durationSeconds: durationSeconds,
          endsAt: Value(optDate(r, 'endsAt', 'timerSessions')),
          remainingSeconds: Value(optInt(r, 'remainingSeconds', 'timerSessions')),
          subsecondMillis: Value(
            optInt(r, 'subsecondMillis', 'timerSessions') ?? 0,
          ),
          status: reqStr(r, 'status', 'timerSessions'),
        ),
      );
    }

    final reminderIds = <int>{};
    final reminders = <RemindersCompanion>[];
    for (final r in rows('reminders')) {
      final id = reqInt(r, 'id', 'reminders');
      ensureUnique(reminderIds, id, 'reminders');
      final taskId = optInt(r, 'taskId', 'reminders');
      final habitId = optInt(r, 'habitId', 'reminders');
      if ((taskId == null) == (habitId == null)) {
        throw const BackupException(
          'Each reminder must target either a task or a habit.',
        );
      }
      final localMinutes = optInt(r, 'localMinutes', 'reminders');
      if (localMinutes != null && (localMinutes < 0 || localMinutes >= 1440)) {
        throw const BackupException('Reminder time out of range.');
      }
      reminders.add(
        RemindersCompanion.insert(
          id: Value(id),
          taskId: Value(taskId),
          habitId: Value(habitId),
          scheduledAt: reqDate(r, 'scheduledAt', 'reminders'),
          localMinutes: Value(localMinutes),
          recurrence: Value(optStr(r, 'recurrence', 'reminders')),
        ),
      );
    }

    final prefKeys = <String>{};
    final preferences = <PreferencesCompanion>[];
    for (final r in rows('preferences')) {
      final key = reqStr(r, 'key', 'preferences');
      if (!prefKeys.add(key)) {
        throw BackupException('Duplicate preference key "$key".');
      }
      preferences.add(
        PreferencesCompanion.insert(
          key: key,
          value: reqStr(r, 'value', 'preferences'),
        ),
      );
    }

    return BackupPreview(
      summary: BackupSummary(
        exportedAt: exportedAt,
        habits: habits.length,
        habitLogs: habitLogs.length,
        tasks: tasks.length,
        notes: notes.length,
        taskLists: taskLists.length,
        timerSessions: timerSessions.length,
        reminders: reminders.length,
        preferences: preferences.length,
      ),
      habits: habits,
      habitSchedules: habitSchedules,
      habitLogs: habitLogs,
      taskLists: taskLists,
      tasks: tasks,
      taskPreviousIds: taskPreviousIds,
      subtasks: subtasks,
      notes: notes,
      tags: tags,
      noteTags: noteTags,
      timerSessions: timerSessions,
      reminders: reminders,
      preferences: preferences,
    );
  }

  Future<void> _clearAll() async {
    await db.delete(db.reminders).go();
    await db.delete(db.noteTags).go();
    await db.delete(db.tags).go();
    await db.delete(db.notes).go();
    await db.delete(db.subtasks).go();
    await db.delete(db.tasks).go();
    await db.delete(db.taskLists).go();
    await db.delete(db.habitLogs).go();
    await db.delete(db.habitSchedules).go();
    await db.delete(db.habits).go();
    await db.delete(db.timerSessions).go();
    await db.delete(db.preferences).go();
  }

  Future<BackupSummary> restore(BackupPreview preview) => db.transaction(() async {
    try {
      await _clearAll();
      await db.batch((b) {
        b.insertAll(db.habits, preview.habits);
        b.insertAll(db.habitSchedules, preview.habitSchedules);
        b.insertAll(db.habitLogs, preview.habitLogs);
        b.insertAll(db.taskLists, preview.taskLists);
        b.insertAll(db.tasks, preview.tasks);
        b.insertAll(db.subtasks, preview.subtasks);
        b.insertAll(db.notes, preview.notes);
        b.insertAll(db.tags, preview.tags);
        b.insertAll(db.noteTags, preview.noteTags);
        b.insertAll(db.timerSessions, preview.timerSessions);
        b.insertAll(db.reminders, preview.reminders);
        b.insertAll(db.preferences, preview.preferences);
      });
      for (final entry in preview.taskPreviousIds.entries) {
        await (db.update(db.tasks)..where((t) => t.id.equals(entry.key))).write(
          TasksCompanion(previousId: Value(entry.value)),
        );
      }
      final issues = await db.customSelect('PRAGMA foreign_key_check').get();
      if (issues.isNotEmpty) {
        throw const BackupException(
          'Backup contains broken references and cannot be restored.',
        );
      }
      return preview.summary;
    } on BackupException {
      rethrow;
    } catch (e) {
      throw BackupException('Could not restore backup: $e');
    }
  });

  Future<void> resetAll() => db.transaction(() async {
    await _clearAll();
    try {
      await db.customStatement('DELETE FROM sqlite_sequence');
    } catch (_) {
      // sqlite_sequence is created only after the first AUTOINCREMENT insert.
    }
  });
}
