import '../reminders/reminder_access.dart';
import '../settings/preferences.dart';
import '../../core/storage/repositories.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import 'habit_store.dart';

const symbols = {
  'Habit': Icons.repeat_rounded,
  'Read': Icons.menu_book_rounded,
  'Study': Icons.school_rounded,
  'Focus': Icons.center_focus_strong,
  'Code': Icons.code,
  'Journal': Icons.edit_note_rounded,
  'Language': Icons.translate_rounded,
  'Move': Icons.directions_run,
  'Workout': Icons.fitness_center_rounded,
  'Gaming': Icons.sports_esports_rounded,
  'Laptop': Icons.laptop_rounded,
  'Meditate': Icons.self_improvement_rounded,
  'Water': Icons.water_drop_outlined,
  'Eat well': Icons.restaurant_rounded,
  'Pills': Icons.medication_outlined,
  'Heart': Icons.favorite_outline_rounded,
  'Rest': Icons.bedtime_outlined,
  'Sun': Icons.wb_sunny_outlined,
  'Music': Icons.music_note,
  'Art': Icons.palette_outlined,
  'Clean': Icons.cleaning_services_rounded,
  'Budget': Icons.savings_outlined,
  'Calls': Icons.call_outlined,
  'Sleep': Icons.hotel_rounded,
};
const palette = {
  'Frost': Nord.cyan,
  'Green': Nord.green,
  'Yellow': Nord.yellow,
  'Purple': Nord.purple,
  'Red': Nord.red,
  'Snow': Nord.border,
};
const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class HabitEditor extends ConsumerStatefulWidget {
  const HabitEditor({super.key, this.entry});
  final Entry? entry;
  @override
  ConsumerState<HabitEditor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<HabitEditor> {
  final form = GlobalKey<FormState>();
  late final old = widget.entry;
  late final name = TextEditingController(text: old?.habit.name);
  late String kind = old?.habit.kind ?? 'check';
  late final target = TextEditingController(
    text: (old?.habit.target ?? 1).toString(),
  );
  late final description = TextEditingController(text: old?.habit.description);
  late String icon = old?.habit.icon ?? 'Habit';
  late int color = old?.habit.color ?? Nord.cyan.toARGB32();
  late int days = old?.schedule?.weekdays ?? 127;
  late int goal = old?.schedule?.weeklyGoal ?? 3;
  late String repeat = old?.schedule?.weeklyGoal != null
      ? 'Weekly'
      : days == 127
      ? 'Daily'
      : 'Weekdays';
  late TimeOfDay? time = old?.reminder == null
      ? null
      : TimeOfDay.fromDateTime(old!.reminder!);
  late DateTime start = DateTime.parse(
    old?.schedule?.effectiveDay ?? dayKey(DateTime.now()),
  );
  bool saving = false;
  @override
  void dispose() {
    name.dispose();
    target.dispose();
    description.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    final today = DateUtils.dateOnly(DateTime.now());
    final date = start.isBefore(today) ? today : start;
    setState(() => saving = true);
    try {
      await ref
          .read(storeProvider)
          .save(
            original: old,
            name: name.text.trim(),
            description: description.text.trim(),
            kind: kind,
            target: kind == 'check' ? 1 : int.parse(target.text),
            color: color,
            icon: icon,
            start: date,
            days: repeat == 'Weekdays' ? days : 127,
            goal: repeat == 'Weekly' ? goal : null,
            reminder: time == null
                ? null
                : DateTime(
                    date.year,
                    date.month,
                    date.day,
                    time!.hour,
                    time!.minute,
                  ),
          );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save habit. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final canChange = old == null || !start.isBefore(today);
    final weekStart = ref.watch(weekStartProvider).value ?? DateTime.monday;
    Widget label(String title) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(title, style: Theme.of(context).textTheme.titleLarge),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(old == null ? 'New habit' : 'Edit habit'),
        actions: [
          TextButton(
            onPressed: saving ? null : save,
            child: const Text('Save'),
          ),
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
                  controller: name,
                  decoration: const InputDecoration(
                    labelText: 'Habit name',
                    hintText: 'Read a book',
                  ),
                  maxLength: 60,
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Enter a habit name'
                      : null,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: description,
                  decoration: const InputDecoration(
                    labelText: 'Description (optional)',
                  ),
                  maxLines: 2,
                ),
                label('Icon'),
                Wrap(
                  children: [
                    for (final e in symbols.entries)
                      IconButton(
                        tooltip: e.key,
                        onPressed: () => setState(() => icon = e.key),
                        style: IconButton.styleFrom(
                          backgroundColor: icon == e.key ? Color(color) : null,
                          foregroundColor: Nord.ink,
                        ),
                        icon: Icon(e.value),
                      ),
                  ],
                ),
                label('Color'),
                Wrap(
                  children: [
                    for (final e in palette.entries)
                      IconButton(
                        tooltip: e.key,
                        onPressed: () =>
                            setState(() => color = e.value.toARGB32()),
                        icon: CircleAvatar(
                          radius: 16,
                          backgroundColor: e.value,
                          child: color == e.value.toARGB32()
                              ? const Icon(
                                  Icons.check,
                                  size: 19,
                                  color: Nord.ink,
                                )
                              : null,
                        ),
                      ),
                  ],
                ),
                label('Daily goal'),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final option in const {
                      'check': 'Check off',
                      'count': 'Count',
                      'duration': 'Minutes',
                    }.entries)
                      ChoiceChip(
                        showCheckmark: false,
                        label: Text(option.value),
                        selected: kind == option.key,
                        onSelected: (_) => setState(() => kind = option.key),
                      ),
                  ],
                ),
                if (kind != 'check')
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: TextFormField(
                      controller: target,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: kind == 'duration'
                            ? 'Target minutes'
                            : 'Target count',
                      ),
                      validator: (v) => (int.tryParse(v ?? '') ?? 0) > 0
                          ? null
                          : 'Enter a positive whole number',
                    ),
                  ),
                label('Repeat'),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final option in ['Daily', 'Weekdays', 'Weekly'])
                      ChoiceChip(
                        label: Text(option),
                        selected: repeat == option,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => repeat = option),
                      ),
                  ],
                ),
                if (repeat == 'Weekdays')
                  Wrap(
                    spacing: 6,
                    children: [
                      for (int offset = 0; offset < 7; offset++)
                        FilterChip(
                          label: Text(weekdays[(weekStart - 1 + offset) % 7]),
                          selected:
                              days & (1 << ((weekStart - 1 + offset) % 7)) != 0,
                          onSelected: (_) => setState(() {
                            final bit = 1 << ((weekStart - 1 + offset) % 7);
                            if (days != bit) days ^= bit;
                          }),
                        ),
                    ],
                  ),
                if (repeat == 'Weekly')
                  Row(
                    children: [
                      Expanded(child: Text('$goal days per week')),
                      IconButton(
                        tooltip: 'Decrease days per week',
                        onPressed: goal > 1
                            ? () => setState(() => goal--)
                            : null,
                        icon: const Icon(Icons.remove),
                      ),
                      IconButton(
                        tooltip: 'Increase days per week',
                        onPressed: goal < 7
                            ? () => setState(() => goal++)
                            : null,
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_outlined),
                  title: Text(
                    canChange ? 'Start date' : 'Schedule changes apply today',
                  ),
                  subtitle: canChange ? Text(dayKey(start)) : null,
                  onTap: !canChange
                      ? null
                      : () async {
                          final date = await showDatePicker(
                            context: context,
                            initialDate: start,
                            firstDate: today,
                            lastDate: DateTime(2100),
                          );
                          if (mounted && date != null) {
                            setState(() => start = date);
                          }
                        },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.alarm),
                  title: const Text('Reminder'),
                  subtitle: Text(time?.format(context) ?? 'Off'),
                  trailing: time == null
                      ? null
                      : IconButton(
                          tooltip: 'Remove reminder',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => time = null),
                        ),
                  onTap: () async {
                    final picked = await showTimePicker(
                      context: context,
                      initialTime: time ?? const TimeOfDay(hour: 8, minute: 0),
                    );
                    if (mounted && picked != null) {
                      setState(() => time = picked);
                    }
                  },
                ),
                if (time != null) ...[
                  Builder(
                    builder: (context) {
                      final mode =
                          ref.watch(habitReminderModeProvider).value ??
                          HabitReminderMode.alarmNotification;
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.alarm_outlined),
                        title: const Text('Habit reminder mode'),
                        subtitle: Text(mode.label),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          final chosen = await pickHabitReminderMode(
                            context,
                            mode,
                          );
                          if (chosen != null) {
                            await ref
                                .read(settingsProvider)
                                .set(
                                  PreferenceKey.habitReminderMode,
                                  chosen.name,
                                );
                          }
                        },
                      );
                    },
                  ),
                  const ReminderAccess(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
