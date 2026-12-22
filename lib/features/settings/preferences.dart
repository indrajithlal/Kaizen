import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/repositories.dart';

enum AppTab {
  habits('/habits', 'Habits'),
  tasks('/tasks', 'Tasks'),
  notes('/notes', 'Notes'),
  timer('/timer', 'Timer');

  const AppTab(this.path, this.label);
  final String path;
  final String label;

  static AppTab parse(String? value) =>
      values.firstWhere((tab) => tab.name == value, orElse: () => AppTab.habits);
}

int parseWeekStart(String? value) =>
    value == 'sunday' ? DateTime.sunday : DateTime.monday;

String weekStartValue(int weekday) =>
    weekday == DateTime.sunday ? 'sunday' : 'monday';

String weekStartLabel(int weekday) =>
    weekday == DateTime.sunday ? 'Sunday' : 'Monday';

final startupTabProvider = StreamProvider<AppTab>(
  (ref) => ref
      .watch(settingsProvider)
      .watch(PreferenceKey.startupTab)
      .map(AppTab.parse),
);

final weekStartProvider = StreamProvider<int>(
  (ref) => ref
      .watch(settingsProvider)
      .watch(PreferenceKey.weekStart)
      .map(parseWeekStart),
);

final hapticsProvider = StreamProvider<bool>(
  (ref) => ref
      .watch(settingsProvider)
      .watch(PreferenceKey.haptics)
      .map((value) => value != 'false'),
);

enum HabitReminderMode {
  notification(
    'Notification only',
    'Standard notification chime without looping.',
  ),
  alarmNotification(
    'Alarm notification',
    'Uses Android’s alarm channel and rings via notifications.',
  ),
  alarmLoud(
    'Loud alarm',
    'Dedicated looping alarm audio and vibration with auto-stop.',
  );

  const HabitReminderMode(this.label, this.description);
  final String label;
  final String description;

  static HabitReminderMode parse(String? value) => values.firstWhere(
    (mode) => mode.name == value,
    orElse: () => HabitReminderMode.alarmNotification,
  );
}

final habitReminderModeProvider = StreamProvider<HabitReminderMode>(
  (ref) => ref
      .watch(settingsProvider)
      .watch(PreferenceKey.habitReminderMode)
      .map(HabitReminderMode.parse),
);

final notificationsEnabledProvider = StreamProvider<bool>(
  (ref) => ref
      .watch(settingsProvider)
      .watch(PreferenceKey.notifications)
      .map((value) => value != 'false'),
);

final initialStartupTabProvider = FutureProvider<AppTab>((ref) async {
  final db = ref.read(databaseProvider);
  final row =
      await (db.select(
            db.preferences,
          )..where((p) => p.key.equals(PreferenceKey.startupTab.name)))
          .getSingleOrNull();
  return AppTab.parse(row?.value);
});

class DataRevision extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final dataRevisionProvider = NotifierProvider<DataRevision, int>(
  DataRevision.new,
);
