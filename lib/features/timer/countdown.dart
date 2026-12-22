import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/database.dart';
import '../../core/storage/repositories.dart';

final timerClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
final countdownStoreProvider = Provider(
  (ref) => CountdownStore(ref.watch(databaseProvider)),
);

enum TimerPhase { ready, running, paused, finished }

enum TimerMode {
  pomodoro('Pomodoro'),
  sleep('Sleep');

  const TimerMode(this.label);
  final String label;

  static TimerMode parse(String? value) =>
      value == 'pomodoro' ? TimerMode.pomodoro : TimerMode.sleep;
}

class Countdown {
  static const maxSeconds = 24 * 60 * 60;
  final int seconds;
  final DateTime? deadline;
  final int? pausedMs;
  const Countdown.ready(this.seconds) : deadline = null, pausedMs = null;
  const Countdown._(this.seconds, this.deadline, this.pausedMs);

  int remaining(DateTime now) =>
      pausedMs ??
      deadline?.difference(now).inMilliseconds.clamp(0, seconds * 1000) ??
      seconds * 1000;
  TimerPhase phase(DateTime now) {
    if (remaining(now) == 0) return TimerPhase.finished;
    if (pausedMs != null) return TimerPhase.paused;
    return deadline == null ? TimerPhase.ready : TimerPhase.running;
  }

  Countdown start(DateTime now) =>
      Countdown._(seconds, now.add(Duration(seconds: seconds)), null);
  Countdown pause(DateTime now) => phase(now) == TimerPhase.running
      ? Countdown._(seconds, null, remaining(now))
      : this;
  Countdown resume(DateTime now) => pausedMs == null
      ? this
      : Countdown._(seconds, now.add(Duration(milliseconds: pausedMs!)), null);
  Countdown cancel() => Countdown.ready(seconds);
  Countdown finish() => Countdown._(seconds, null, 0);
}

class CountdownStore {
  final AppDatabase db;
  CountdownStore(this.db);

  Future<TimerMode> loadMode() async {
    final pref =
        await (db.select(db.preferences)
              ..where((p) => p.key.equals(PreferenceKey.timerMode.name)))
            .getSingleOrNull();
    return TimerMode.parse(pref?.value);
  }

  Future<void> saveMode(TimerMode mode) =>
      SettingsRepository(db).set(PreferenceKey.timerMode, mode.name);

  PreferenceKey _durationKey(TimerMode mode) => mode == TimerMode.pomodoro
      ? PreferenceKey.lastPomodoroSeconds
      : PreferenceKey.lastTimerSeconds;

  // One active slot. Repaint ticks never write to storage.
  Future<Countdown> load(DateTime now, {TimerMode? mode}) async {
    final activeMode = mode ?? await loadMode();
    final row = await (db.select(
      db.timerSessions,
    )..where((t) => t.id.equals(1))).getSingleOrNull();
    if (row == null) {
      final pref =
          await (db.select(db.preferences)
                ..where((p) => p.key.equals(_durationKey(activeMode).name)))
              .getSingleOrNull();
      final seconds = int.tryParse(pref?.value ?? '') ?? 0;
      return Countdown.ready(
        seconds > 0 && seconds <= Countdown.maxSeconds ? seconds : 1500,
      );
    }
    final duration = row.durationSeconds;
    if (row.status == 'running' && row.endsAt != null) {
      final end = row.endsAt!.add(Duration(milliseconds: row.subsecondMillis));
      final value = Countdown._(duration, end, null);
      if (value.phase(now) == TimerPhase.running) return value;
      final finished = value.finish();
      await save(finished, mode: activeMode);
      return finished;
    }
    if (row.status == 'paused') {
      return Countdown._(
        duration,
        null,
        (row.remainingSeconds ?? 0) * 1000 + row.subsecondMillis,
      );
    }
    return Countdown.ready(duration).finish();
  }

  Future<void> save(Countdown value, {TimerMode mode = TimerMode.sleep}) =>
      db.transaction(() async {
        if (value.seconds < 1 || value.seconds > Countdown.maxSeconds) {
          throw RangeError('Timer duration out of range');
        }
        await SettingsRepository(
          db,
        ).set(_durationKey(mode), value.seconds.toString());
    final end = value.deadline;
    final left = value.pausedMs;
    if (end == null && left == null) {
      await (db.delete(db.timerSessions)..where((t) => t.id.equals(1))).go();
      return;
    }
    await db
        .into(db.timerSessions)
        .insertOnConflictUpdate(
          TimerSessionsCompanion.insert(
            id: const Value(1),
            durationSeconds: value.seconds,
            endsAt: Value(end),
            remainingSeconds: Value(left == null ? null : left ~/ 1000),
            subsecondMillis: Value(end?.millisecond ?? left! % 1000),
            status: end != null
                ? 'running'
                : left == 0
                ? 'finished'
                : 'paused',
          ),
        );
  });
}
