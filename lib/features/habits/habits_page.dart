import 'analytics.dart';
import 'analytics_page.dart';
import 'dart:async';
import 'package:flutter/services.dart';
import 'tracking.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/storage/database.dart';
import '../../core/storage/repositories.dart';
import '../../core/theme.dart';
import '../../shared/state_views.dart';
import '../settings/preferences.dart';
import '../settings/settings_page.dart';
import 'habit_editor.dart';
import 'habit_store.dart';

String summary(Entry entry, BuildContext context) {
  final s = entry.schedule;
  final mask = s?.weekdays ?? 127;
  final repeat = s?.weeklyGoal != null
      ? '${s!.weeklyGoal} days/week'
      : mask == 127
      ? 'Daily'
      : [
          for (int i = 0; i < 7; i++)
            if (mask & (1 << i) != 0) weekdays[i],
        ].join(' ');
  return [
    if (entry.reminder != null)
      TimeOfDay.fromDateTime(entry.reminder!).format(context),
    repeat,
    if (s != null && s.effectiveDay.compareTo(dayKey(DateTime.now())) > 0)
      'Starts ${s.effectiveDay}',
  ].join(' · ');
}

class HabitsPage extends ConsumerStatefulWidget {
  const HabitsPage({super.key});
  @override
  ConsumerState<HabitsPage> createState() => _HabitsState();
}

class _HabitsState extends ConsumerState<HabitsPage> {
  bool archived = false;
  DateTime? selected;
  Timer? midnight;
  late final AppLifecycleListener lifecycle;
  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onResume: refresh);
    refresh();
  }

  void refresh() {
    midnight?.cancel();
    final now = DateTime.now();
    midnight = Timer(
      DateTime(now.year, now.month, now.day + 1).difference(now),
      refresh,
    );
    setState(() {});
  }

  @override
  void dispose() {
    midnight?.cancel();
    lifecycle.dispose();
    super.dispose();
  }

  Future<void> pickDay() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final result = await showDatePicker(
      context: context,
      initialDate: selected ?? today,
      firstDate: DateTime(2000),
      lastDate: today,
    );
    if (mounted && result != null) {
      setState(() => selected = result == today ? null : result);
    }
  }

  Future<void> record(Habit h, DateTime date, int value, {bool skip = false}) =>
      change(() async {
        final store = ref.read(storeProvider);
        final prefs = ref.read(settingsProvider);
        await store.record(h.id, date, value, skip: skip);
        if (await prefs.watch(PreferenceKey.haptics).first != 'false') {
          await HapticFeedback.lightImpact();
        }
      });
  Future<void> adjust(Habit h, DayProgress p, DateTime date) async {
    var value = p.amount;
    final key = GlobalKey<FormState>();
    final result = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(h.name),
        content: Form(
          key: key,
          child: TextFormField(
            initialValue: value.toString(),
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: p.kind == 'duration' ? 'Minutes' : 'Count',
            ),
            validator: (s) => (int.tryParse(s ?? '') ?? -1) < 0
                ? 'Enter zero or a positive whole number'
                : null,
            onSaved: (s) => value = int.parse(s!),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) {
                key.currentState!.save();
                Navigator.pop(context, value);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (mounted && result != null) await record(h, date, result);
  }

  Widget check(Habit h, DayProgress p, DateTime date) {
    final enabled = !archived && p.scheduled;
    return IconButton(
      tooltip: !enabled
          ? 'Not scheduled'
          : p.skipped
          ? 'Undo skip'
          : p.done
          ? 'Undo completion'
          : 'Complete habit',
      onPressed: enabled
          ? () => record(h, date, p.done || p.skipped ? 0 : p.target)
          : null,
      icon: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        transitionBuilder: (child, a) =>
            ScaleTransition(scale: a, child: child),
        child: CircleAvatar(
          key: ValueKey((p.done, p.skipped)),
          backgroundColor: p.done
              ? Nord.green
              : p.skipped
              ? Nord.border
              : Color(h.color ?? Nord.cyan.toARGB32()),
          foregroundColor: Nord.ink,
          child: Icon(
            p.done
                ? Icons.check
                : p.skipped
                ? Icons.remove
                : symbols[h.icon] ?? Icons.repeat_rounded,
          ),
        ),
      ),
    );
  }

  void statistics([Entry? entry]) {
    final history = ref.read(historyProvider).value;
    final all = ref.read(entriesProvider).value;
    if (history == null || all == null) return;
    final weekStart = ref.read(weekStartProvider).value ?? DateTime.monday;
    final today = DateTime.now();
    final reports = {
      for (final e
          in entry == null ? all.where((e) => !e.habit.archived) : [entry])
        e: HabitReport(
          history.schedules[e.habit.id] ?? [],
          history.logs[e.habit.id] ?? {},
          today,
          weekStart: weekStart,
        ),
    };
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => AnalyticsPage(
          reports: reports,
          today: today,
          entry: entry,
          weekStart: weekStart,
        ),
      ),
    );
  }

  void edit([Entry? entry]) {
    Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => HabitEditor(entry: entry)));
  }

  Future<void> change(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update habits. Try again.')),
        );
      }
    }
  }

  Future<void> menu(Entry entry, DayProgress p, DateTime date) async {
    final h = entry.habit;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final option in [
              if (!archived && p.scheduled) ...[
                if (p.kind != 'check') 'Edit progress',
                p.skipped ? 'Undo skip' : 'Skip day',
              ],
              'Statistics',
              'Edit',
              h.archived ? 'Restore' : 'Archive',
              'Delete',
            ])
              ListTile(
                title: Text(option),
                onTap: () => Navigator.pop(context, option),
              ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'Edit progress') return adjust(h, p, date);
    if (action == 'Skip day' || action == 'Undo skip') {
      return record(h, date, 0, skip: action == 'Skip day');
    }
    if (action == 'Statistics') {
      statistics(entry);
      return;
    }
    if (action == 'Edit') {
      edit(entry);
      return;
    }
    if (action == 'Delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Delete habit?'),
          content: Text(
            '“${h.name}” and all its history will be permanently deleted.',
          ),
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
      );
      if (!mounted || ok != true) return;
    }
    await change(() async {
      final repo = ref.read(habitsProvider);
      if (action == 'Delete') {
        await repo.remove(h.id);
      } else {
        await repo.update(h.id, HabitsCompanion(archived: Value(!h.archived)));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    final history = ref.watch(historyProvider);
    final date = selected ?? DateUtils.dateOnly(DateTime.now());
    if (history.hasError) {
      return ErrorState(
        message: 'Could not load habit history.',
        onRetry: () => ref.invalidate(historyProvider),
      );
    }
    final data = history.value;
    if (data == null) return const Center(child: CircularProgressIndicator());
    return Scaffold(
      floatingActionButton: archived
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton.small(
                  heroTag: 'statistics',
                  tooltip: 'Statistics',
                  onPressed: () => statistics(),
                  child: const Icon(Icons.bar_chart_rounded),
                ),
                const SizedBox(width: 10),
                FloatingActionButton(
                  tooltip: 'Add habit',
                  onPressed: () => edit(),
                  child: const Icon(LucideIcons.plus, size: 30),
                ),
              ],
            ),
      body: SafeArea(
        bottom: false,
        child: ref
            .watch(entriesProvider)
            .when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) => ErrorState(
                message: 'Could not load habits.',
                onRetry: () => ref.invalidate(entriesProvider),
              ),
              data: (all) {
                final items = all
                    .where((e) => e.habit.archived == archived)
                    .toList();
                final weekStart =
                    ref.watch(weekStartProvider).value ?? DateTime.monday;
                final stats = {
                  for (final item in items)
                    item.habit.id: progressFor(
                      data.schedules[item.habit.id] ?? [],
                      data.logs[item.habit.id] ?? {},
                      date,
                      weekStart: weekStart,
                    ),
                };
                final total = stats.values.where((p) => p.due).length;
                final done = stats.values
                    .where((p) => p.done && p.scheduled)
                    .length;
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 30, 12, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  archived ? 'Archived' : 'Habits',
                                  style: type.headlineLarge,
                                ),
                              ),
                              if (!archived)
                                IconButton(
                                  tooltip: 'Choose day',
                                  onPressed: pickDay,
                                  icon: const Icon(
                                    Icons.calendar_month_outlined,
                                  ),
                                ),
                              IconButton(
                                tooltip: archived
                                    ? 'Active habits'
                                    : 'Archived habits',
                                onPressed: () =>
                                    setState(() => archived = !archived),
                                icon: Icon(
                                  archived
                                      ? Icons.arrow_back
                                      : Icons.archive_outlined,
                                ),
                              ),
                              if (!archived) const SettingsButton(),
                            ],
                          ),
                          Text(
                            archived
                                ? '${items.length} archived'
                                : '$done/$total completed ${selected == null ? "today" : dayKey(date)}',
                            style: type.titleMedium?.copyWith(
                              color: Nord.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!archived) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                        child: LinearProgressIndicator(
                          value: total == 0 ? 0 : done / total,
                          minHeight: 6,
                          color: Nord.blue,
                          backgroundColor: Nord.border,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      if (selected != null)
                        TextButton(
                          onPressed: () => setState(() => selected = null),
                          child: const Text('Back to today'),
                        ),
                    ],
                    Expanded(
                      child: items.isEmpty
                          ? SingleChildScrollView(
                              child: EmptyState(
                                icon: archived
                                    ? Icons.archive_outlined
                                    : LucideIcons.circleCheck,
                                title: archived
                                    ? 'No archived habits'
                                    : 'No habits scheduled',
                                subtitle: archived
                                    ? 'Archived habits appear here so you can restore them anytime.'
                                    : 'Tap + to add your first habit.',
                              ),
                            )
                          : ReorderableListView.builder(
                              buildDefaultDragHandles: false,
                              padding: const EdgeInsets.fromLTRB(14, 0, 14, 96),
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
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(32),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Nord.ink.withValues(
                                              alpha: 0.16,
                                            ),
                                            blurRadius: 16,
                                            offset: const Offset(0, 6),
                                          ),
                                        ],
                                      ),
                                      child: Material(
                                        color: Nord.card,
                                        borderRadius: BorderRadius.circular(32),
                                        clipBehavior: Clip.antiAlias,
                                        child: Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            14,
                                            12,
                                            8,
                                            12,
                                          ),
                                          child: Row(
                                            children: [
                                              check(
                                                items[index].habit,
                                                stats[items[index].habit.id]!,
                                                date,
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: Text(
                                                  items[index].habit.name,
                                                  style: type.titleLarge,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              const Padding(
                                                padding: EdgeInsets.all(12),
                                                child: Icon(Icons.more_horiz),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                              itemCount: items.length,
                              onReorderItem: (from, to) {
                                final ordered = items.toList();
                                ordered.insert(to, ordered.removeAt(from));
                                change(
                                  () =>
                                      ref.read(storeProvider).reorder(ordered),
                                );
                              },
                              itemBuilder: (context, index) {
                                final item = items[index], h = item.habit;
                                final p = stats[h.id]!;
                                final canToggle = !archived && p.scheduled;
                                final card = Padding(
                                  key: ValueKey(h.id),
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Material(
                                    color: Nord.card,
                                    borderRadius: BorderRadius.circular(32),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: archived
                                          ? () => edit(item)
                                          : canToggle
                                          ? () => record(
                                              h,
                                              date,
                                              p.done || p.skipped
                                                  ? 0
                                                  : p.target,
                                            )
                                          : null,
                                      child: Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                          14,
                                          12,
                                          8,
                                          12,
                                        ),
                                        child: Row(
                                          children: [
                                            check(h, p, date),
                                            const SizedBox(width: 6),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    h.name,
                                                    style: type.titleLarge,
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                  Text(
                                                    selected == null
                                                        ? summary(item, context)
                                                        : dayKey(date),
                                                    style: type.bodySmall,
                                                  ),
                                                  if (!archived) ...[
                                                    if (!p.scheduled ||
                                                        p.skipped)
                                                      Text(
                                                        p.skipped
                                                            ? 'Skipped'
                                                            : 'Not scheduled',
                                                        style: type.bodySmall,
                                                      ),
                                                    if (p.scheduled &&
                                                        p.kind != 'check')
                                                      TextButton(
                                                        onPressed: () =>
                                                            adjust(h, p, date),
                                                        child: Text(
                                                          '${p.amount}/${p.target}${p.kind == "duration" ? " min" : ""} · Edit',
                                                        ),
                                                      ),
                                                    if (p.weekly)
                                                      Text(
                                                        '${p.weekCount}/${p.schedule!.weeklyGoal} this week',
                                                        style: type.bodySmall,
                                                      ),
                                                    Wrap(
                                                      crossAxisAlignment:
                                                          WrapCrossAlignment
                                                              .center,
                                                      children: [
                                                        const Icon(
                                                          Icons
                                                              .local_fire_department_rounded,
                                                          size: 16,
                                                          color: Nord.blue,
                                                        ),
                                                        const SizedBox(width: 4),
                                                        Text(
                                                          '${p.current} ${p.weekly ? "wk" : "d"} · Best ${p.best}',
                                                          style: type.bodySmall,
                                                        ),
                                                      ],
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'Habit options',
                                              onPressed: () =>
                                                  menu(item, p, date),
                                              icon: const Icon(
                                                Icons.more_horiz,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                                if (archived) return card;
                                return ReorderableDelayedDragStartListener(
                                  key: ValueKey(h.id),
                                  index: index,
                                  child: card,
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
      ),
    );
  }
}
