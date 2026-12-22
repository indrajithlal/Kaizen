import '../reminders/reminder_access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/database.dart';
import 'task_store.dart';

String dueText(BuildContext context, DateTime date) =>
    '${MaterialLocalizations.of(context).formatMediumDate(date)} · ${TimeOfDay.fromDateTime(date).format(context)}';

class TaskEditor extends ConsumerStatefulWidget {
  const TaskEditor({super.key, required this.board, this.task, this.listId});
  final Task? task;
  final Board board;
  final int? listId;
  @override
  ConsumerState<TaskEditor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<TaskEditor> {
  final form = GlobalKey<FormState>();
  late final old = widget.task;
  late final title = TextEditingController(text: old?.title);
  late final description = TextEditingController(text: old?.description);
  final sub = TextEditingController();
  late final steps = <StepData>[...?widget.board.steps[old?.id]];
  late int listId = old?.listId ?? widget.listId ?? 0;
  late int priority = old?.priority ?? 0;
  late DateTime? due = old?.dueAt;
  late String repeat = old?.recurrence ?? 'Never';
  bool saving = false;
  late bool notify = old?.notifyAtDue ?? true;
  @override
  void dispose() {
    title.dispose();
    description.dispose();
    sub.dispose();
    super.dispose();
  }

  void addStep() {
    if (sub.text.trim().isEmpty) return;
    setState(() => steps.add((title: sub.text.trim(), done: false)));
    sub.clear();
  }

  Future<void> pick() async {
    final day = await showDatePicker(
      context: context,
      initialDate: due ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2200),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(due ?? DateTime.now()),
    );
    if (time != null && mounted) {
      setState(
        () => due = DateTime(
          day.year,
          day.month,
          day.day,
          time.hour,
          time.minute,
        ),
      );
    }
  }

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    addStep();
    setState(() => saving = true);
    try {
      await ref
          .read(taskStoreProvider)
          .save(
            old: old,
            title: title.text,
            description: description.text.trim(),
            listId: listId == 0 ? null : listId,
            due: due,
            notifyAtDue: notify,
            priority: priority,
            repeat: repeat == 'Never' ? null : repeat,
            steps: steps,
          );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save task. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(old == null ? 'New task' : 'Edit task'),
      actions: [
        TextButton(onPressed: saving ? null : save, child: const Text('Save')),
      ],
    ),
    body: SafeArea(
      child: Form(
        key: form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: title,
                decoration: const InputDecoration(labelText: 'Task name'),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Enter a task name' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: description,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: listId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'List'),
                items: [
                  const DropdownMenuItem(
                    value: 0,
                    child: Text('Uncategorized'),
                  ),
                  for (final l in widget.board.lists)
                    DropdownMenuItem(
                      value: l.id,
                      child: Text(l.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() => listId = v!),
              ),
              const SizedBox(height: 18),
              Text('Priority', style: Theme.of(context).textTheme.titleLarge),
              Wrap(
                spacing: 6,
                children: [
                  for (final (i, label) in priorities.indexed)
                    ChoiceChip(
                      label: Text(label),
                      showCheckmark: false,
                      selected: priority == i,
                      onSelected: (_) => setState(() => priority = i),
                    ),
                ],
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: const Text('Due date and time'),
                subtitle: Text(
                  due == null ? 'No deadline' : dueText(context, due!),
                ),
                onTap: pick,
                trailing: due == null
                    ? null
                    : IconButton(
                        tooltip: 'Clear deadline',
                        onPressed: () => setState(() {
                          due = null;
                          repeat = 'Never';
                        }),
                        icon: const Icon(Icons.close),
                      ),
              ),
              if (due != null) ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Remind at deadline'),
                  value: notify,
                  onChanged: (v) => setState(() => notify = v),
                ),
                if (notify) const ReminderAccess(),
                Text('Repeat', style: Theme.of(context).textTheme.titleLarge),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final label in intervals)
                      ChoiceChip(
                        label: Text(label),
                        selected: repeat == label,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => repeat = label),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Text('Subtasks', style: Theme.of(context).textTheme.titleLarge),
              for (final (i, s) in steps.indexed)
                Row(
                  children: [
                    Checkbox(
                      value: s.done,
                      onChanged: (v) =>
                          setState(() => steps[i] = (title: s.title, done: v!)),
                    ),
                    Expanded(child: Text(s.title)),
                    IconButton(
                      tooltip: 'Remove subtask',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => steps.removeAt(i)),
                    ),
                  ],
                ),
              TextField(
                controller: sub,
                onSubmitted: (_) => addStep(),
                decoration: InputDecoration(
                  labelText: 'New subtask',
                  suffixIcon: IconButton(
                    tooltip: 'Add subtask',
                    onPressed: addStep,
                    icon: const Icon(Icons.add),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
