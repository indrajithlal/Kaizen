import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'database.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

class Repository<T extends Entity, D extends DataClass> {
  Repository(this.db, this.table);
  final AppDatabase db;
  final TableInfo<T, D> table;

  Future<int> add(Insertable<D> row) => db.into(table).insert(row);
  Future<D?> find(int id) =>
      (db.select(table)..where((t) => t.id.equals(id))).getSingleOrNull();
  Stream<List<D>> watchAll() => db.select(table).watch();
  Future<int> update(int id, UpdateCompanion<D> changes) =>
      (db.update(table)..where((t) => t.id.equals(id))).write(changes);
  Future<int> remove(int id) =>
      (db.delete(table)..where((t) => t.id.equals(id))).go();
}

Provider<Repository<T, D>> _repository<T extends Entity, D extends DataClass>(
  TableInfo<T, D> Function(AppDatabase) selectTable,
) => Provider((ref) {
  final db = ref.watch(databaseProvider);
  return Repository(db, selectTable(db));
});

final habitsProvider = _repository((db) => db.habits);
final habitSchedulesProvider = _repository((db) => db.habitSchedules);
final habitLogsProvider = _repository((db) => db.habitLogs);
final taskListsProvider = _repository((db) => db.taskLists);
final tasksProvider = _repository((db) => db.tasks);
final subtasksProvider = _repository((db) => db.subtasks);
final notesProvider = _repository((db) => db.notes);
final tagsProvider = _repository((db) => db.tags);
final noteTagsProvider = _repository((db) => db.noteTags);
final timerSessionsProvider = _repository((db) => db.timerSessions);
final remindersProvider = _repository((db) => db.reminders);

enum PreferenceKey {
  startupTab,
  weekStart,
  haptics,
  notifications,
  habitReminderMode,
  timerMode,
  lastTimerSeconds,
  lastPomodoroSeconds,
  notesLayout,
}

class SettingsRepository {
  SettingsRepository(this.db);
  final AppDatabase db;
  Future<void> set(PreferenceKey key, String value) async {
    await db
        .into(db.preferences)
        .insertOnConflictUpdate(
          PreferencesCompanion.insert(key: key.name, value: value),
        );
  }

  Stream<String?> watch(PreferenceKey key) =>
      (db.select(db.preferences)..where((p) => p.key.equals(key.name)))
          .watchSingleOrNull()
          .map((row) => row?.value);
}

final settingsProvider = Provider(
  (ref) => SettingsRepository(ref.watch(databaseProvider)),
);
