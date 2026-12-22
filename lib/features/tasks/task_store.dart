import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/database.dart';
import '../../core/storage/repositories.dart';

const priorities = ['Normal', 'Low', 'Medium', 'High'];
const intervals = ['Never', 'Daily', 'Weekly', 'Monthly'];

enum TaskFilter { all, today, upcoming, overdue }

enum SubtaskOutcome { unchanged, completedParent, reopenedParent }

typedef StepData = ({String title, bool done});
typedef Board = ({
  List<TaskList> lists,
  List<Task> tasks,
  Map<int, List<StepData>> steps,
  Map<int, List<Subtask>> subtaskRows,
});

final taskStoreProvider = Provider(
  (ref) => TaskStore(ref.watch(databaseProvider)),
);
final boardProvider = StreamProvider(
  (ref) => ref.watch(taskStoreProvider).watch(),
);

bool matchesDate(Task task, TaskFilter filter, DateTime now) {
  final due = task.dueAt;
  if (filter == TaskFilter.all) return true;
  if (due == null) return false;
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  return switch (filter) {
    TaskFilter.today =>
      !due.isBefore(DateTime(now.year, now.month, now.day)) &&
          due.isBefore(tomorrow),
    TaskFilter.overdue => !task.completed && due.isBefore(now),
    TaskFilter.upcoming => !due.isBefore(tomorrow),
    _ => true,
  };
}

DateTime nextDue(DateTime date, String rule) {
  if (rule == 'Monthly') {
    final last = DateTime(date.year, date.month + 2, 0).day;
    return DateTime(
      date.year,
      date.month + 1,
      date.day.clamp(1, last),
      date.hour,
      date.minute,
    );
  }
  return DateTime(
    date.year,
    date.month,
    date.day + (rule == 'Weekly' ? 7 : 1),
    date.hour,
    date.minute,
  );
}

class TaskStore {
  TaskStore(this.db);
  final AppDatabase db;
  Future<Board> _loadBoard() async {
    final steps = <int, List<StepData>>{};
    final subtaskRows = <int, List<Subtask>>{};
    for (final s in await (db.select(
      db.subtasks,
    )..orderBy([(s) => OrderingTerm.asc(s.id)])).get()) {
      (steps[s.taskId] ??= []).add((title: s.title, done: s.completed));
      (subtaskRows[s.taskId] ??= []).add(s);
    }
    final tasks =
        await (db.select(db.tasks)..orderBy([
              (t) => OrderingTerm.asc(t.position),
              (t) => OrderingTerm.asc(t.id),
            ]))
            .get();
    final lists =
        await (db.select(
          db.taskLists,
        )..orderBy([(l) => OrderingTerm.asc(l.id)])).get();
    return (
      lists: lists,
      tasks: tasks,
      steps: steps,
      subtaskRows: subtaskRows,
    );
  }

  Stream<Board> watch() async* {
    yield await _loadBoard();
    await for (final _ in db.tableUpdates(
      TableUpdateQuery.onAllTables([db.taskLists, db.tasks, db.subtasks]),
    )) {
      yield await _loadBoard();
    }
  }

  Future<void> writeSteps(int id, List<StepData> steps) async {
    await (db.delete(db.subtasks)..where((s) => s.taskId.equals(id))).go();
    for (final s in steps) {
      await db
          .into(db.subtasks)
          .insert(
            SubtasksCompanion.insert(
              taskId: id,
              title: s.title,
              completed: Value(s.done),
            ),
          );
    }
  }

  Future<int> save({
    Task? old,
    required String title,
    String? description,
    int? listId,
    DateTime? due,
    int priority = 0,
    bool? notifyAtDue,
    String? repeat,
    List<StepData> steps = const [],
  }) => db.transaction(() async {
    if (title.trim().isEmpty ||
        repeat != null &&
            (due == null || !intervals.skip(1).contains(repeat))) {
      throw ArgumentError('Invalid task');
    }
    final row = TasksCompanion.insert(
      title: title.trim(),
      description: Value(description),
      listId: Value(listId),
      dueAt: Value(due),
      notifyAtDue: Value(notifyAtDue ?? old?.notifyAtDue ?? true),
      priority: Value(priority),
      recurrence: Value(repeat),
    );
    late final int id;
    if (old == null) {
      final last =
          await (db.select(db.tasks)
                ..orderBy([(t) => OrderingTerm.desc(t.position)])
                ..limit(1))
              .getSingleOrNull();
      id = await db
          .into(db.tasks)
          .insert(row.copyWith(position: Value((last?.position ?? -1) + 1)));
    } else {
      id = old.id;
      // An edited successor is independent. Undoing the previous occurrence
      // must never discard changes made to this task.
      if (old.previousId != null) {
        await (db.update(db.tasks)..where((t) => t.id.equals(old.previousId!)))
            .write(const TasksCompanion(recurrence: Value(null)));
      }
      await (db.update(db.tasks)..where((t) => t.id.equals(id))).write(
        row.copyWith(previousId: const Value(null)),
      );
    }
    await writeSteps(id, steps);
    return id;
  });

  Future<void> toggle(Task task) => db.transaction(() async {
    final t = db.tasks;
    final changed =
        await (db.update(t)..where(
              (r) => r.id.equals(task.id) & r.completed.equals(task.completed),
            ))
            .write(TasksCompanion(completed: Value(!task.completed)));
    if (changed == 0) return;
    if (task.completed) {
      final next = await (db.select(
        t,
      )..where((r) => r.previousId.equals(task.id))).getSingleOrNull();
      if (next != null) {
        if (next.completed) {
          await (db.update(t)..where((r) => r.id.equals(next.id))).write(
            const TasksCompanion(previousId: Value(null)),
          );
          await (db.update(t)..where((r) => r.id.equals(task.id))).write(
            const TasksCompanion(recurrence: Value(null)),
          );
        } else {
          await (db.delete(t)..where((r) => r.id.equals(next.id))).go();
        }
      }
    } else if (task.recurrence != null && task.dueAt != null) {
      final newId = await db
          .into(t)
          .insert(
            task
                .toCompanion(false)
                .copyWith(
                  id: const Value.absent(),
                  previousId: Value(task.id),
                  dueAt: Value(nextDue(task.dueAt!, task.recurrence!)),
                ),
          );
      final steps = await (db.select(
        db.subtasks,
      )..where((s) => s.taskId.equals(task.id))).get();
      await writeSteps(newId, [
        for (final s in steps) (title: s.title, done: false),
      ]);
    }
  });

  /// Toggles a subtask, completing the parent when all subtasks finish or
  /// reopening a completed parent when a subtask is unchecked.
  Future<SubtaskOutcome> toggleSubtask(Task task, Subtask step) =>
      db.transaction(() async {
        final nextDone = !step.completed;
        await (db.update(db.subtasks)..where((s) => s.id.equals(step.id)))
            .write(SubtasksCompanion(completed: Value(nextDone)));
        if (!nextDone) {
          if (task.completed) {
            await toggle(task);
            return SubtaskOutcome.reopenedParent;
          }
          return SubtaskOutcome.unchanged;
        }
        if (task.completed) return SubtaskOutcome.unchanged;
        final all = await (db.select(
          db.subtasks,
        )..where((s) => s.taskId.equals(task.id))).get();
        if (all.isNotEmpty && all.every((s) => s.completed)) {
          await toggle(task);
          return SubtaskOutcome.completedParent;
        }
        return SubtaskOutcome.unchanged;
      });

  Future<void> reorder(List<Task> all, List<Task> visible, int from, int to) =>
      db.transaction(() async {
        final ordered = visible.toList();
        ordered.insert(to, ordered.removeAt(from));
        final ids = visible.map((t) => t.id).toSet();
        var n = 0;
        for (final (index, task) in all.indexed) {
          final id = ids.contains(task.id) ? ordered[n++].id : task.id;
          await (db.update(db.tasks)..where((t) => t.id.equals(id))).write(
            TasksCompanion(position: Value(index)),
          );
        }
      });
}
