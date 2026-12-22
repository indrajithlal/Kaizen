import 'package:flutter/material.dart';
import '../../core/theme.dart';
import 'analytics.dart';
import 'habit_store.dart';

class AnalyticsPage extends StatefulWidget {
  const AnalyticsPage({
    super.key,
    required this.reports,
    required this.today,
    this.entry,
    this.weekStart = DateTime.monday,
  });
  final Map<Entry, HabitReport> reports;
  final Entry? entry;
  final DateTime today;
  final int weekStart;
  @override
  State<AnalyticsPage> createState() => _AnalyticsState();
}

class _AnalyticsState extends State<AnalyticsPage> {
  bool monthly = false;
  late final today = civil(widget.today);
  late DateTime month = DateTime.utc(today.year, today.month);
  late DateTime selected = today;
  late final reports = widget.reports;
  late final type = Theme.of(context).textTheme;
  String get weekLetters =>
      widget.weekStart == DateTime.sunday ? 'SMTWTFS' : 'MTWTFSS';
  String get weekStartName =>
      widget.weekStart == DateTime.sunday ? 'Sunday' : 'Monday';

  Widget panel(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Material(
      color: Nord.card,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: type.titleLarge),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    ),
  );

  Widget pair(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(value, style: type.titleMedium),
      ],
    ),
  );

  Widget bar(String label, Score score) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        SizedBox(width: 64, child: Text(label, style: type.bodySmall)),
        Expanded(
          child: LinearProgressIndicator(
            value: score.rate ?? 0,
            backgroundColor: Nord.border,
            color: Nord.blue,
            minHeight: 10,
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        SizedBox(
          width: 52,
          child: Text(
            score.percent,
            textAlign: TextAlign.end,
            style: type.titleMedium,
          ),
        ),
      ],
    ),
  );

  Widget trend() {
    final loc = MaterialLocalizations.of(context);
    final rows = <Widget>[];
    for (int i = 5; i >= 0; i--) {
      final first = monthly
          ? DateTime.utc(today.year, today.month - i)
          : startOfWeek(today, widget.weekStart).subtract(Duration(days: 7 * i));
      final last = monthly
          ? DateTime.utc(first.year, first.month + 1, 0)
          : first.add(const Duration(days: 6));
      rows.add(
        bar(
          monthly
              ? loc
                    .formatShortMonthDay(first)
                    .replaceAll(RegExp(r'\d+'), '')
                    .trim()
              : loc.formatShortMonthDay(first),
          combined(reports.values, first, last),
        ),
      );
    }
    return panel('Consistency', [
      Wrap(
        spacing: 8,
        children: [
          for (final mode in [false, true])
            ChoiceChip(
              showCheckmark: false,
              label: Text(mode ? 'Monthly' : 'Weekly'),
              selected: monthly == mode,
              onSelected: (_) => setState(() => monthly = mode),
            ),
        ],
      ),
      ...rows,
      const SizedBox(height: 8),
      Text(
        'Weeks start $weekStartName. Skips are excluded. Weekly goals count up to the target. A dash means no eligible days.',
        style: type.bodySmall,
      ),
    ]);
  }

  Widget heatmap() {
    final start = startOfWeek(today, widget.weekStart)
        .subtract(const Duration(days: 84));
    final counts = <DateTime, int>{};
    var peak = 1;
    for (int i = 0; i < 91; i++) {
      final day = start.add(Duration(days: i));
      final n = reports.values.where((r) => r.days[day]?.done == true).length;
      counts[day] = n;
      if (n > peak) peak = n;
    }
    Widget cell(DateTime day) {
      final n = counts[day]!;
      final color = day.isAfter(today)
          ? Colors.transparent
          : n == 0
          ? Nord.border
          : Color.lerp(Nord.cyan, Nord.slate, n / peak)!;
      return Expanded(
        child: Tooltip(
          message: '${dayKey(day)} · $n completed',
          child: AspectRatio(
            aspectRatio: 1,
            child: Container(
              margin: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
      );
    }

    return panel('Last 13 weeks', [
      for (int i = 0; i < 7; i++)
        Row(
          children: [
            SizedBox(
              width: 20,
              child: Text(weekLetters[i], style: type.bodySmall),
            ),
            for (int w = 0; w < 13; w++)
              cell(start.add(Duration(days: w * 7 + i))),
          ],
        ),
      const SizedBox(height: 10),
      Text('Completed habits per day · 0 to $peak', style: type.bodySmall),
    ]);
  }

  Widget calendar(HabitReport report) {
    final loc = MaterialLocalizations.of(context);
    final first = startOfWeek(month, widget.weekStart);
    final end = DateTime.utc(month.year, month.month + 1, 0);
    final rows = end.difference(first).inDays ~/ 7 + 1;
    void move(int by) => setState(() {
      month = DateTime.utc(month.year, month.month + by);
      selected = month;
    });
    Widget cell(DateTime date) {
      final p = report.days[date];
      final color = p == null
          ? Colors.transparent
          : p.skipped
          ? Nord.yellow
          : p.done
          ? Nord.green
          : p.amount > 0
          ? Nord.cyan
          : Nord.border;
      final enabled = date.month == month.month && !date.isAfter(today);
      return Expanded(
        child: InkWell(
          onTap: enabled ? () => setState(() => selected = date) : null,
          child: Container(
            alignment: Alignment.center,
            height: 38,
            margin: const EdgeInsets.all(1),
            decoration: BoxDecoration(
              color: enabled ? color : null,
              borderRadius: BorderRadius.circular(10),
              border: selected == date
                  ? Border.all(color: Nord.slate, width: 2)
                  : null,
            ),
            child: Text(
              date.month != month.month ? '' : '${date.day}',
              style: type.bodySmall?.copyWith(
                color: enabled ? Nord.ink : Nord.blue,
              ),
            ),
          ),
        ),
      );
    }

    final p = report.days[selected];
    final status = p == null
        ? 'Not scheduled'
        : p.skipped
        ? 'Skipped'
        : p.kind == 'check'
        ? (p.done ? 'Completed' : 'Incomplete')
        : '${p.amount}/${p.target}${p.kind == "duration" ? " min" : ""}';
    return panel('Completion calendar', [
      Row(
        children: [
          IconButton(
            tooltip: 'Previous month',
            onPressed: month.year == 2000 && month.month == 1
                ? null
                : () => move(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Text(
              loc.formatMonthYear(month),
              textAlign: TextAlign.center,
              style: type.titleMedium,
            ),
          ),
          IconButton(
            tooltip: 'Next month',
            onPressed: end.isBefore(today) ? () => move(1) : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      Row(
        children: [
          for (final letter in weekLetters.split(''))
            Expanded(child: Center(child: Text(letter))),
        ],
      ),
      for (int w = 0; w < rows; w++)
        Row(
          children: [
            for (int i = 0; i < 7; i++)
              cell(first.add(Duration(days: 7 * w + i))),
          ],
        ),
      const SizedBox(height: 10),
      Text(
        '${loc.formatShortMonthDay(selected)} · $status',
        style: type.titleMedium,
      ),
      Text(
        'Green completed · Blue partial · Yellow skipped',
        style: type.bodySmall,
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final total = combined(reports.values);
    final single = reports[entry];
    final unit = single?.streak.weekly == true ? 'weeks' : 'days';
    final ranked =
        reports.entries
            .map((e) => (entry: e.key, report: e.value, score: e.value.range()))
            .toList()
          ..sort((a, b) => (b.score.rate ?? -1).compareTo(a.score.rate ?? -1));
    return Scaffold(
      appBar: AppBar(title: Text(entry?.habit.name ?? 'Statistics')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (reports.isEmpty)
              const Center(child: Text('Add a habit to see your statistics.'))
            else ...[
              if (entry != null && entry.habit.description.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(entry.habit.description),
                ),
              panel(entry == null ? 'Active habits' : 'All time', [
                Text(total.percent, style: type.headlineLarge),
                Text('Consistency · ${total.earned} of ${total.due} goals met'),
                const Divider(),
                pair('Completions', '${total.completions}'),
                pair('Skipped', '${total.skips}'),
                if (single != null) ...[
                  pair('Current streak', '${single.streak.current} $unit'),
                  pair('Best streak', '${single.streak.best} $unit'),
                ],
                pair(
                  'This week',
                  combined(
                    reports.values,
                    startOfWeek(today, widget.weekStart),
                    today,
                  ).percent,
                ),
                pair(
                  'This month',
                  combined(
                    reports.values,
                    DateTime.utc(today.year, today.month),
                    today,
                  ).percent,
                ),
              ]),
              if (single != null) calendar(single),
              if (entry == null)
                panel('Habits by consistency', [
                  for (final row in ranked)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(row.entry.habit.name),
                      subtitle: Text('${row.score.completions} completions'),
                      trailing: Text(
                        row.score.percent,
                        style: type.titleMedium,
                      ),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => AnalyticsPage(
                            reports: {row.entry: row.report},
                            entry: row.entry,
                            today: today,
                            weekStart: widget.weekStart,
                          ),
                        ),
                      ),
                    ),
                ]),
              trend(),
              heatmap(),
            ],
          ],
        ),
      ),
    );
  }
}
