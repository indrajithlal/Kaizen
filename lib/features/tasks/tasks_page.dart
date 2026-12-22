import 'dart:async';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/database.dart';
import '../../core/storage/repositories.dart';
import '../../core/theme.dart';
import '../../shared/state_views.dart';
import '../settings/settings_page.dart';
import 'task_store.dart';
import 'task_editor.dart';

class TasksPage extends ConsumerStatefulWidget {
  const TasksPage({super.key});
  @override
  ConsumerState<TasksPage> createState() => _TasksState();
}

class _TasksState extends ConsumerState<TasksPage> {
  int? listId;
  TaskFilter filter = TaskFilter.all;
  bool expanded = false;
  final Set<int> expandedTasks = {};
  late final Timer clock;
  @override
  void initState() {
    super.initState();
    clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    clock.cancel();
    super.dispose();
  }

  void edit(Board board, [Task? task]) {
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => TaskEditor(board: board, task: task, listId: listId),
      ),
    );
  }

  Future<void> run(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update tasks. Try again.')),
        );
      }
    }
  }

  Future<bool> confirm(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Nord.red),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> manage(Board board, [TaskList? old]) async {
    final key = GlobalKey<FormState>();
    var name = old?.name ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(old == null ? 'New list' : 'Edit list'),
        content: Form(
          key: key,
          child: TextFormField(
            initialValue: name,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'List name'),
            onChanged: (v) => name = v.trim(),
            validator: (_) {
              if (name.isEmpty) return 'Enter a list name';
              if (['all', 'uncategorized'].contains(name.toLowerCase()) ||
                  board.lists.any(
                    (l) =>
                        l.id != old?.id &&
                        l.name.toLowerCase() == name.toLowerCase(),
                  )) {
                return 'Choose another name';
              }
              return null;
            },
          ),
        ),
        actions: [
          if (old != null)
            TextButton(
              onPressed: () => Navigator.pop(context, 'delete'),
              child: const Text('Delete'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) Navigator.pop(context, 'save');
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    final repo = ref.read(taskListsProvider);
    await run(() async {
      if (old == null) {
        final id = await repo.add(TaskListsCompanion.insert(name: name));
        ref.invalidate(boardProvider);
        if (mounted) {
          setState(() {
            listId = id;
            filter = TaskFilter.all;
          });
        }
      } else if (result == 'delete') {
        if (await confirm(
          'Delete list?',
          'Tasks in “${old.name}” will become uncategorized.',
        )) {
          await repo.remove(old.id);
          ref.invalidate(boardProvider);
          if (mounted) setState(() => listId = null);
        }
      } else {
        await repo.update(old.id, TaskListsCompanion(name: Value(name)));
        ref.invalidate(boardProvider);
      }
    });
  }

  Future<void> toggle(Task task) => run(() async {
    final store = ref.read(taskStoreProvider);
    await store.toggle(task);
    if (!mounted) return;
    final messages = ScaffoldMessenger.of(context)..clearSnackBars();
    if (!task.completed) {
      messages.showSnackBar(
        SnackBar(
          content: Text(
            task.recurrence == null
                ? 'Task completed'
                : 'Completed · Next task created',
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () =>
                run(() => store.toggle(task.copyWith(completed: true))),
          ),
        ),
      );
    }
  });
  Future<void> toggleSubtask(Task task, Subtask step) => run(() async {
    final store = ref.read(taskStoreProvider);
    final outcome = await store.toggleSubtask(task, step);
    if (!mounted || outcome == SubtaskOutcome.unchanged) return;
    final messages = ScaffoldMessenger.of(context)..clearSnackBars();
    if (outcome == SubtaskOutcome.completedParent) {
      setState(() => expandedTasks.remove(task.id));
      messages.showSnackBar(
        SnackBar(
          content: Text(
            task.recurrence == null
                ? 'All subtasks done · Task completed'
                : 'Completed · Next task created',
          ),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () =>
                run(() => store.toggle(task.copyWith(completed: true))),
          ),
        ),
      );
    } else {
      messages.showSnackBar(
        const SnackBar(content: Text('Subtask unchecked · Task reopened')),
      );
    }
  });

  Future<void> remove(Task task) async {
    if (await confirm(
          'Delete task?',
          '“${task.title}” and its subtasks will be deleted.',
        ) &&
        mounted) {
      await run(() async {
        await ref.read(tasksProvider).remove(task.id);
      });
    }
  }

  Widget row(Board board, Task t, int index, int length, DateTime now) {
    final subtaskRows = board.subtaskRows[t.id] ?? const [];
    final hasSteps = subtaskRows.isNotEmpty;
    final isOpen = hasSteps && expandedTasks.contains(t.id);
    final type = Theme.of(context).textTheme;
    final details = [
      if (t.dueAt != null) dueText(context, t.dueAt!),
      if (t.recurrence != null) t.recurrence!,
      if (t.priority != 0) priorities[t.priority],
      if (hasSteps)
        '${subtaskRows.where((s) => s.completed).length}/${subtaskRows.length} subtasks',
    ].join(' · ');
    const round = Radius.circular(22);
    final radius = BorderRadius.vertical(
      top: index == 0 ? round : const Radius.circular(5),
      bottom: index == length - 1 ? round : const Radius.circular(5),
    );
    final card = Dismissible(
      key: ValueKey('dismiss-${t.id}'),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          await toggle(t);
        } else {
          await remove(t);
        }
        return false;
      },
      background: Container(
        margin: const EdgeInsets.only(bottom: 2),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(color: Nord.green, borderRadius: radius),
        child: const Icon(Icons.check, color: Nord.ink),
      ),
      secondaryBackground: Container(
        margin: const EdgeInsets.only(bottom: 2),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(color: Nord.red, borderRadius: radius),
        child: const Icon(Icons.delete_outline, color: Nord.snow),
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Material(
          color: Nord.card,
          clipBehavior: Clip.antiAlias,
          borderRadius: radius,
          child: Column(
            children: [
              InkWell(
                onTap: hasSteps
                    ? () => setState(() {
                        if (!expandedTasks.remove(t.id)) {
                          expandedTasks.add(t.id);
                        }
                      })
                    : () => toggle(t),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: t.completed ? 'Reopen task' : 'Complete task',
                      onPressed: () => toggle(t),
                      icon: Icon(
                        t.completed
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        color: t.completed ? Nord.blue : Nord.muted,
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t.title,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: type.titleLarge?.copyWith(
                                decoration: t.completed
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            if (details.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Row(
                                  children: [
                                    if (t.dueAt != null) ...[
                                      Icon(
                                        Icons.alarm,
                                        size: 13,
                                        color: matchesDate(
                                              t,
                                              TaskFilter.overdue,
                                              now,
                                            )
                                            ? const Color(0xff923442)
                                            : Nord.muted,
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    Expanded(
                                      child: Text(
                                        details,
                                        style: type.bodySmall?.copyWith(
                                          color: matchesDate(
                                                t,
                                                TaskFilter.overdue,
                                                now,
                                              )
                                              ? const Color(0xff923442)
                                              : Nord.muted,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (hasSteps)
                      Icon(
                        isOpen ? Icons.expand_less : Icons.expand_more,
                        color: Nord.muted,
                      ),
                    PopupMenuButton<String>(
                      tooltip: 'Task options',
                      onSelected: (action) {
                        if (action == 'Edit') {
                          edit(board, t);
                        } else {
                          remove(t);
                        }
                      },
                      itemBuilder: (_) => [
                        for (final option in ['Edit', 'Delete'])
                          PopupMenuItem(value: option, child: Text(option)),
                      ],
                    ),
                  ],
                ),
              ),
              if (isOpen)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                  child: Column(
                    children: [
                      const Divider(height: 1),
                      for (final step in subtaskRows)
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => toggleSubtask(t, step),
                          child: Row(
                            children: [
                              Checkbox(
                                visualDensity: VisualDensity.compact,
                                value: step.completed,
                                onChanged: (_) => toggleSubtask(t, step),
                              ),
                              Expanded(
                                child: Text(
                                  step.title,
                                  style: type.bodyMedium?.copyWith(
                                    color: step.completed
                                        ? Nord.muted
                                        : Nord.ink,
                                    decoration: step.completed
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (t.completed) {
      return KeyedSubtree(key: ValueKey(t.id), child: card);
    }
    return ReorderableDelayedDragStartListener(
      key: ValueKey(t.id),
      index: index,
      child: card,
    );
  }

  @override
  Widget build(BuildContext context) => ref
      .watch(boardProvider)
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => ErrorState(
          message: 'Could not load tasks.',
          onRetry: () => ref.invalidate(boardProvider),
        ),
        data: (board) {
          final type = Theme.of(context).textTheme;
          final now = DateTime.now();
          final selected = board.lists.where((l) => l.id == listId).firstOrNull;
          final tasks = board.tasks.where(
            (t) => listId == null || (t.listId ?? 0) == listId,
          );
          final active = tasks
              .where((t) => !t.completed && matchesDate(t, filter, now))
              .toList();
          final done = tasks
              .where((t) => t.completed && matchesDate(t, filter, now))
              .toList();
          final lists = <int?, String>{
            null: 'All',
            for (final list in board.lists) list.id: list.name,
            0: 'Uncategorized',
          };
          return Scaffold(
            floatingActionButton: FloatingActionButton(
              heroTag: 'newTask',
              tooltip: 'Add task',
              onPressed: () => edit(board),
              child: const Icon(Icons.add, size: 30),
            ),
            body: SafeArea(
              bottom: false,
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 30, 12, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text('Tasks', style: type.headlineLarge),
                              ),
                              PopupMenuButton<TaskFilter>(
                                tooltip: 'Filter tasks',
                                initialValue: filter,
                                icon: const Icon(Icons.filter_list),
                                onSelected: (v) => setState(() => filter = v),
                                itemBuilder: (_) => [
                                  for (final f in TaskFilter.values)
                                    PopupMenuItem(
                                      value: f,
                                      child: Text(
                                        f.name[0].toUpperCase() +
                                            f.name.substring(1),
                                      ),
                                    ),
                                ],
                              ),
                              const SettingsButton(),
                            ],
                          ),
                          Text(
                            '${tasks.where((t) => t.completed).length} completed',
                            style: type.titleMedium?.copyWith(
                              color: Nord.muted,
                            ),
                          ),
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              Expanded(
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      for (final e in lists.entries)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 6,
                                          ),
                                          child: ChoiceChip(
                                            label: Text(e.value),
                                            showCheckmark: false,
                                            selectedColor: Nord.slate,
                                            backgroundColor: Nord.card,
                                            side: BorderSide.none,
                                            labelStyle: TextStyle(
                                              color: listId == e.key
                                                  ? Nord.snow
                                                  : Nord.ink,
                                              fontWeight: FontWeight.w600,
                                            ),
                                            selected: listId == e.key,
                                            onSelected: (_) =>
                                                setState(() => listId = e.key),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              IconButton.filledTonal(
                                tooltip: 'Add list',
                                onPressed: () => manage(board),
                                icon: const Icon(Icons.add),
                              ),
                              if (selected != null)
                                IconButton.filledTonal(
                                  tooltip: 'Edit list',
                                  onPressed: () => manage(board, selected),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                            ],
                          ),
                          if (filter != TaskFilter.all)
                            InputChip(
                              label: Text('Filter · ${filter.name}'),
                              onDeleted: () =>
                                  setState(() => filter = TaskFilter.all),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (active.isEmpty)
                    SliverToBoxAdapter(
                      child: EmptyState(
                        compact: filter == TaskFilter.all && done.isNotEmpty,
                        icon: filter != TaskFilter.all
                            ? Icons.filter_list_off
                            : done.isEmpty
                            ? Icons.checklist_rounded
                            : Icons.task_alt_rounded,
                        title: filter != TaskFilter.all
                            ? 'No matching tasks'
                            : done.isEmpty
                            ? 'No tasks yet'
                            : 'All caught up',
                        subtitle: filter != TaskFilter.all
                            ? 'Try clearing the active filter.'
                            : done.isEmpty
                            ? 'Tap + to capture your first task.'
                            : null,
                      ),
                    ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    sliver: SliverReorderableList(
                      itemCount: active.length,
                      proxyDecorator: (child, index, animation) {
                        final scale = Tween<double>(
                          begin: 1.0,
                          end: 1.02,
                        ).animate(
                          CurvedAnimation(
                            parent: animation,
                            curve: Curves.easeOut,
                          ),
                        );
                        return ScaleTransition(
                          scale: scale,
                          child: Material(
                            color: Colors.transparent,
                            elevation: 6,
                            shadowColor: Nord.ink.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(22),
                            clipBehavior: Clip.antiAlias,
                            child: child,
                          ),
                        );
                      },
                      onReorderItem: (from, to) => run(
                        () => ref
                            .read(taskStoreProvider)
                            .reorder(board.tasks, active, from, to),
                      ),
                      itemBuilder: (_, i) =>
                          row(board, active[i], i, active.length, now),
                    ),
                  ),
                  if (done.isNotEmpty)
                    SliverToBoxAdapter(
                      child: ListTile(
                        title: Text('Completed (${done.length})'),
                        trailing: Icon(
                          expanded ? Icons.expand_less : Icons.expand_more,
                        ),
                        onTap: () => setState(() => expanded = !expanded),
                      ),
                    ),
                  if (expanded)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      sliver: SliverList.builder(
                        itemCount: done.length,
                        itemBuilder: (_, i) =>
                            row(board, done[i], i, done.length, now),
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 100)),
                ],
              ),
            ),
          );
        },
      );
}
