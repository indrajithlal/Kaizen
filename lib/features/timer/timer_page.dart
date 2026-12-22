import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme.dart';
import '../../shared/state_views.dart';
import '../settings/preferences.dart';
import '../settings/settings_page.dart';
import 'countdown.dart';
import 'duration_picker.dart';
import 'sleep_access.dart';

class TimerPage extends ConsumerStatefulWidget {
  const TimerPage({super.key});
  @override
  ConsumerState<TimerPage> createState() => _TimerState();
}

class _TimerState extends ConsumerState<TimerPage> {
  Countdown? current;
  TimerMode mode = TimerMode.sleep;
  SleepAccess access = const SleepAccess();
  late final SleepBridge bridge;
  Timer? tick;
  late final AppLifecycleListener lifecycle;
  bool busy = false, foreground = true, visible = true;
  DateTime now() => ref.read(timerClockProvider)();

  Future<void> checkAccess() async {
    try {
      final updated = await bridge.call('status');
      if (mounted) setState(() => access = updated);
    } catch (_) {
      if (mounted) setState(() => access = const SleepAccess());
    }
  }

  @override
  void initState() {
    super.initState();
    bridge = ref.read(sleepBridgeProvider);
    checkAccess();
    lifecycle = AppLifecycleListener(
      onPause: () {
        foreground = false;
        tick?.cancel();
      },
      onResume: () {
        foreground = true;
        checkAccess();
        refresh();
      },
    );
    load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    visible = TickerMode.valuesOf(context).enabled;
    tick?.cancel();
    if (!visible) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) refresh();
    });
  }

  @override
  void dispose() {
    tick?.cancel();
    lifecycle.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() => busy = true);
    try {
      final store = ref.read(countdownStoreProvider);
      mode = await store.loadMode();
      current = await store.load(now(), mode: mode);
    } catch (_) {
      current = null;
    } finally {
      if (mounted) {
        setState(() => busy = false);
        refresh();
      }
    }
  }

  Future<void> switchMode(TimerMode nextMode) async {
    if (busy || nextMode == mode) return;
    final timer = current;
    if (timer != null) {
      final phase = timer.phase(now());
      if (phase == TimerPhase.running || phase == TimerPhase.paused) return;
    }
    setState(() => busy = true);
    try {
      final store = ref.read(countdownStoreProvider);
      if (timer != null && timer.phase(now()) == TimerPhase.finished) {
        if (access.pomodoroRinging) {
          access = await bridge.call('cancel');
        }
        await store.save(timer.cancel(), mode: mode);
      }
      await store.saveMode(nextMode);
      final loaded = await store.load(now(), mode: nextMode);
      if (mounted) {
        setState(() {
          mode = nextMode;
          current = loaded;
        });
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not switch timer mode.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
        refresh();
      }
    }
  }

  Future<void> commit(Countdown next) async {
    if (busy) return;
    tick?.cancel();
    setState(() => busy = true);
    try {
      final store = ref.read(countdownStoreProvider);
      final previous = current!;
      if (next.deadline != null) {
        await store.save(next, mode: mode);
        try {
          access = await bridge.schedule(
            next.deadline!,
            mode == TimerMode.sleep && access.enabled,
            mode: mode.name,
          );
        } catch (_) {
          await store.save(previous, mode: mode);
          await checkAccess();
          rethrow;
        }
      } else {
        // Only explicit cancellation or pause disarms Android. A foreground
        // repaint at zero must never race and cancel the actual lock/alarm receiver.
        if ((previous.deadline != null && next.pausedMs != 0) ||
            (previous.pausedMs == 0 && next.pausedMs == null && access.pomodoroRinging)) {
          access = await bridge.call('cancel');
          current = next;
        }
        await store.save(next, mode: mode);
      }
      current = next;
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Timer update failed. Check permissions in Settings and try again.',
          ),
        ),
      );
      if (next.pausedMs == 0) current = next;
    } finally {
      if (mounted) {
        setState(() => busy = false);
        refresh();
      }
    }
  }

  Future<void> stopAlarm() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      access = await bridge.call('cancel');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not stop alarm.')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void refresh() {
    tick?.cancel();
    final timer = current;
    if (!visible ||
        !foreground ||
        busy ||
        timer == null ||
        timer.deadline == null) {
      return;
    }
    final ms = timer.remaining(now());
    if (ms == 0) {
      commit(timer.finish());
      return;
    }
    setState(() {});
    tick = Timer(Duration(milliseconds: (ms - 1) % 1000 + 1), refresh);
  }

  Future<void> custom() async {
    final seconds = await showDialog<int>(
      context: context,
      builder: (_) => DurationPicker(seconds: current!.seconds),
    );
    if (mounted && seconds != null) await commit(Countdown.ready(seconds));
  }

  Widget _modeSelector(bool locked) {
    Widget option(TimerMode target, IconData icon, Color activeColor) {
      final selected = mode == target;
      return Expanded(
        child: Material(
          color: selected ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: locked || busy ? null : () => switchMode(target),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: selected ? Nord.snow : Nord.muted,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      target.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: selected ? Nord.snow : Nord.muted,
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

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 180),
      opacity: locked ? 0.6 : 1,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Nord.card,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          children: [
            option(TimerMode.pomodoro, Icons.timelapse_rounded, Nord.blue),
            const SizedBox(width: 4),
            option(TimerMode.sleep, Icons.bedtime_outlined, Nord.slate),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(dataRevisionProvider, (_, _) {
      if (mounted) load();
    });
    final timer = current;
    if (timer == null) {
      return busy
          ? const Center(child: CircularProgressIndicator())
          : ErrorState(message: 'Could not load timer.', onRetry: load);
    }
    final instant = now();
    final phase = timer.phase(instant);
    final left = timer.remaining(instant);
    final running = phase == TimerPhase.running;
    final paused = phase == TimerPhase.paused;
    final finished = phase == TimerPhase.finished;
    final isPomodoro = mode == TimerMode.pomodoro;
    final accent = isPomodoro ? Nord.blue : Nord.purple;
    final buttonColor = isPomodoro ? Nord.blue : Nord.slate;
    final presets = isPomodoro ? const [15, 25, 45, 60] : const [5, 15, 30, 60];
    final type = Theme.of(context).textTheme;
    final status = switch (phase) {
      TimerPhase.ready => 'Ready',
      TimerPhase.running => isPomodoro ? 'Focusing' : 'Running',
      TimerPhase.paused => 'Paused',
      TimerPhase.finished => 'Time’s up',
    };

    final (IconData badgeIcon, String badgeText, Color badgeBg) = isPomodoro
        ? (
            finished && access.pomodoroRinging
                ? Icons.notifications_active_outlined
                : Icons.alarm_rounded,
            finished && access.pomodoroRinging
                ? 'Alarm ringing · Tap Stop alarm'
                : 'Rings an alarm when focus ends',
            Nord.cyan.withValues(alpha: 0.28),
          )
        : running
        ? (
            access.armed(timer.deadline)
                ? Icons.lock_clock_outlined
                : Icons.info_outline,
            access.armed(timer.deadline)
                ? 'Phone will lock at expiry'
                : 'Countdown only · Lock not armed',
            access.armed(timer.deadline)
                ? Nord.purple.withValues(alpha: 0.28)
                : Nord.card,
          )
        : access.enabled
        ? (
            access.ready
                ? Icons.lock_clock_outlined
                : Icons.warning_amber_rounded,
            access.ready
                ? 'Device locking enabled · Locks phone'
                : 'Check lock permissions in Settings',
            access.ready
                ? Nord.purple.withValues(alpha: 0.28)
                : Nord.yellow.withValues(alpha: 0.45),
          )
        : (
            Icons.bedtime_outlined,
            'Countdown only · Locking off in Settings',
            Nord.card,
          );

    final size = (MediaQuery.sizeOf(context).height * 0.30).clamp(168.0, 268.0);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 30, 12, 28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          isPomodoro ? 'Pomodoro' : 'Screen Timeout',
                          style: type.headlineLarge,
                        ),
                      ),
                      const SettingsButton(),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _modeSelector(running || paused),
                  if (running || paused)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Cancel timer to switch mode',
                        textAlign: TextAlign.center,
                        style: type.bodySmall?.copyWith(color: Nord.muted),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(badgeIcon, size: 17, color: Nord.ink),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            badgeText,
                            textAlign: TextAlign.center,
                            style: type.bodySmall?.copyWith(
                              color: Nord.ink,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (running && !access.notifications)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Countdown notification is off',
                        textAlign: TextAlign.center,
                        style: type.bodySmall?.copyWith(color: Nord.muted),
                      ),
                    ),
                  const SizedBox(height: 14),
                  Center(
                    child: SizedBox.square(
                      dimension: size,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned.fill(
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: TweenAnimationBuilder<double>(
                                duration: const Duration(milliseconds: 240),
                                tween: Tween(
                                  end: left / (timer.seconds * 1000),
                                ),
                                builder: (context, fraction, _) =>
                                    CircularProgressIndicator(
                                      value: fraction,
                                      strokeWidth: 12,
                                      strokeCap: StrokeCap.round,
                                      backgroundColor: finished
                                          ? Nord.green
                                          : Nord.border,
                                      color: paused ? Nord.muted : accent,
                                    ),
                              ),
                            ),
                          ),
                          FractionallySizedBox(
                            widthFactor: 0.74,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  finished
                                      ? Icons.check_circle_outline
                                      : paused
                                      ? Icons.pause_circle_outline
                                      : isPomodoro
                                      ? Icons.timelapse_rounded
                                      : Icons.bedtime_outlined,
                                  color: paused ? Nord.muted : accent,
                                ),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    timerText((left + 999) ~/ 1000),
                                    style: type.headlineLarge?.copyWith(
                                      fontSize: 52,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 200),
                                  child: Text(
                                    status,
                                    key: ValueKey(status),
                                    style: type.titleMedium,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (!running && !paused) ...[
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final minutes in presets)
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text('${minutes}m'),
                            selected: timer.seconds == minutes * 60,
                            selectedColor: buttonColor,
                            backgroundColor: Nord.card,
                            side: BorderSide.none,
                            labelStyle: TextStyle(
                              color: timer.seconds == minutes * 60
                                  ? Nord.snow
                                  : Nord.ink,
                              fontWeight: FontWeight.bold,
                            ),
                            onSelected: busy
                                ? null
                                : (_) => commit(Countdown.ready(minutes * 60)),
                          ),
                      ],
                    ),
                    TextButton.icon(
                      onPressed: busy ? null : custom,
                      icon: const Icon(Icons.tune),
                      label: const Text('Custom duration'),
                    ),
                  ] else
                    Center(
                      child: Text(
                        running
                            ? 'Ends at ${TimeOfDay.fromDateTime(timer.deadline!).format(context)}'
                            : 'Paused at ${timerText((left + 999) ~/ 1000)}',
                        style: type.titleMedium,
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (finished && isPomodoro && access.pomodoroRinging) ...[
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Nord.red,
                        foregroundColor: Nord.snow,
                        minimumSize: const Size.fromHeight(56),
                      ),
                      onPressed: busy ? null : stopAlarm,
                      icon: const Icon(Icons.alarm_off_rounded),
                      label: const Text('Stop alarm'),
                    ),
                    const SizedBox(height: 8),
                  ],
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: buttonColor,
                      foregroundColor: Nord.snow,
                      minimumSize: const Size.fromHeight(56),
                    ),
                    onPressed: busy
                        ? null
                        : () {
                            final time = now();
                            commit(
                              running
                                  ? timer.pause(time)
                                  : paused
                                  ? timer.resume(time)
                                  : timer.start(time),
                            );
                          },
                    icon: Icon(
                      running
                          ? Icons.pause_rounded
                          : finished
                          ? Icons.replay
                          : Icons.play_arrow_rounded,
                    ),
                    label: Text(
                      running
                          ? 'Pause'
                          : paused
                          ? 'Resume'
                          : finished
                          ? 'Start again'
                          : 'Start timer',
                    ),
                  ),
                  if (running || paused)
                    TextButton(
                      onPressed: busy ? null : () => commit(timer.cancel()),
                      child: const Text('Cancel timer'),
                    ),
                  if (finished)
                    TextButton(
                      onPressed: busy ? null : () => commit(timer.cancel()),
                      child: Text('Reset to ${timerText(timer.seconds)}'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
