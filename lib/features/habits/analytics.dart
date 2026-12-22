import '../../core/storage/database.dart';
import 'tracking.dart';

DateTime civil(DateTime date) => DateTime.utc(date.year, date.month, date.day);
DateTime startOfWeek(DateTime date, [int weekStart = DateTime.monday]) {
  final offset = (date.weekday - weekStart + 7) % 7;
  return civil(date).subtract(Duration(days: offset));
}

DateTime monday(DateTime date) => startOfWeek(date, DateTime.monday);

class Score {
  int earned = 0, due = 0, completions = 0, skips = 0;
  double? get rate => due == 0 ? null : earned / due;
  String get percent => rate == null ? '—' : '${(rate! * 100).round()}%';
  void add(Score other) {
    earned += other.earned;
    due += other.due;
    completions += other.completions;
    skips += other.skips;
  }
}

class HabitReport {
  final Map<DateTime, DayProgress> days = {};
  final Map<DateTime, Score> scores = {};
  late final DayProgress streak;
  HabitReport(
    List<HabitSchedule> schedules,
    Map<String, HabitLog> logs,
    DateTime today, {
    int weekStart = DateTime.monday,
  }) {
    final pending = <DateTime>[];
    int? quota;
    var successes = 0;
    // Credit weekly completions first. Assign any remaining obligations to
    // the latest eligible dates so weeks crossing months are counted once.
    void finishWeek() {
      if (quota != null) {
        for (final date in pending.reversed.take(
          (quota! - successes).clamp(0, pending.length),
        )) {
          scores[date]!.due++;
        }
      }
      pending.clear();
      successes = 0;
    }

    streak = progressFor(
      schedules,
      logs,
      today,
      weekStart: weekStart,
      onDay: (date, p) {
        if (date.weekday == weekStart || quota != p.schedule!.weeklyGoal) {
          finishWeek();
        }
        quota = p.schedule!.weeklyGoal;
        if (!p.scheduled) return;
        days[date] = p;
        final score = scores[date] = Score();
        if (p.skipped) {
          score.skips++;
          return;
        }
        if (p.done) {
          score.completions++;
          if (quota == null || successes < quota!) {
            score.earned++;
            score.due++;
          }
          successes++;
        } else if (quota == null) {
          score.due++;
        } else {
          pending.add(date);
        }
      },
    );
    finishWeek();
  }

  Score range([DateTime? start, DateTime? end]) {
    final result = Score();
    for (final e in scores.entries) {
      if (start != null && e.key.isBefore(civil(start))) continue;
      if (end != null && e.key.isAfter(civil(end))) continue;
      result.add(e.value);
    }
    return result;
  }
}

Score combined(
  Iterable<HabitReport> reports, [
  DateTime? start,
  DateTime? end,
]) {
  final total = Score();
  for (final report in reports) {
    total.add(report.range(start, end));
  }
  return total;
}
