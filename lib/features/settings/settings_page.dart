import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/storage/repositories.dart';
import '../../core/theme.dart';
import '../habits/habit_store.dart';
import '../notes/note_store.dart';
import '../reminders/reminder_access.dart';
import '../timer/sleep_access.dart';
import 'archives_page.dart';
import 'backup.dart';
import 'preferences.dart';

const appVersion = '1.0.0+1';

class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Settings',
    onPressed: () => Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
    ),
    icon: const Icon(LucideIcons.settings),
  );
}

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  SleepAccess sleepAccess = const SleepAccess();
  bool busy = false;
  late final AppLifecycleListener lifecycle;

  @override
  void initState() {
    super.initState();
    lifecycle = AppLifecycleListener(onResume: _checkSleep);
    _checkSleep();
  }

  @override
  void dispose() {
    lifecycle.dispose();
    super.dispose();
  }

  Future<void> _checkSleep() async {
    try {
      final status = await ref.read(sleepBridgeProvider).call('status');
      if (mounted) setState(() => sleepAccess = status);
    } catch (_) {
      if (mounted) setState(() => sleepAccess = const SleepAccess());
    }
  }

  Future<void> _disarmSleepBestEffort() async {
    try {
      final status = await ref.read(sleepBridgeProvider).call('cancel');
      if (mounted) setState(() => sleepAccess = status);
    } catch (_) {
      // Non-Android environments or unavailable channel.
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _setPref(PreferenceKey key, String value) async {
    try {
      await ref.read(settingsProvider).set(key, value);
    } catch (_) {
      _message('Could not save setting. Try again.');
    }
  }

  Future<void> _pickStartupTab(AppTab current) async {
    final chosen = await showModalBottomSheet<AppTab>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final tab in AppTab.values)
              ListTile(
                title: Text(tab.label),
                trailing: tab == current
                    ? const Icon(Icons.check, color: Nord.blue)
                    : null,
                onTap: () => Navigator.pop(context, tab),
              ),
          ],
        ),
      ),
    );
    if (chosen != null) await _setPref(PreferenceKey.startupTab, chosen.name);
  }

  Future<void> _pickWeekStart(int current) async {
    final chosen = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final day in [DateTime.monday, DateTime.sunday])
              ListTile(
                title: Text(weekStartLabel(day)),
                trailing: day == current
                    ? const Icon(Icons.check, color: Nord.blue)
                    : null,
                onTap: () => Navigator.pop(context, day),
              ),
          ],
        ),
      ),
    );
    if (chosen != null) {
      await _setPref(PreferenceKey.weekStart, weekStartValue(chosen));
    }
  }

  Future<void> _openSleepSetup() async {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(builder: (_) => SleepSetup(access: sleepAccess)),
    );
    if (mounted) await _checkSleep();
  }

  Future<void> _exportBackup() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final json = await ref.read(backupServiceProvider).exportJson();
      final saved = await ref
          .read(backupBridgeProvider)
          .saveFile(backupFileName(DateTime.now()), json);
      if (saved) _message('Backup saved.');
    } catch (_) {
      _message('Could not export backup. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _restoreBackup() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final raw = await ref.read(backupBridgeProvider).openFile();
      if (raw == null) return;
      final service = ref.read(backupServiceProvider);
      final preview = service.parseAndValidate(raw);
      if (!mounted) return;
      setState(() => busy = false);
      final summary = preview.summary;
      final exported = summary.exportedAt == null
          ? 'Unknown date'
          : '${MaterialLocalizations.of(context).formatMediumDate(summary.exportedAt!)} '
                '${TimeOfDay.fromDateTime(summary.exportedAt!).format(context)}';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Restore backup?'),
          content: Text(
            'This replaces all current Kaizen data with the backup from $exported.\n\n'
            '${summary.habits} habits · ${summary.habitLogs} logs\n'
            '${summary.tasks} tasks · ${summary.notes} notes\n'
            '${summary.reminders} reminders · ${summary.preferences} settings',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Restore'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      setState(() => busy = true);
      final result = await service.restore(preview);
      ref.read(dataRevisionProvider.notifier).bump();
      await _disarmSleepBestEffort();
      _message(
        'Restored ${result.habits} habits, ${result.tasks} tasks, ${result.notes} notes.',
      );
    } on BackupException catch (e) {
      _message(e.message);
    } catch (_) {
      _message('Could not restore backup. Check the file and try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _resetAll() async {
    if (busy) return;
    var acknowledged = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          scrollable: true,
          title: const Text('Reset all data?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'All habits, logs, tasks, notes, timers, reminders, and settings will be permanently deleted.',
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: acknowledged,
                onChanged: (v) => setDialogState(() => acknowledged = v ?? false),
                title: const Text('I understand this cannot be undone'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Nord.red),
              onPressed: acknowledged
                  ? () => Navigator.pop(context, true)
                  : null,
              child: const Text('Reset'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      await ref.read(backupServiceProvider).resetAll();
      ref.read(dataRevisionProvider.notifier).bump();
      await _disarmSleepBestEffort();
      _message('All data reset.');
    } catch (_) {
      _message('Could not reset data. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(color: Nord.muted),
          ),
        ),
        Material(
          color: Nord.card,
          borderRadius: BorderRadius.circular(24),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Column(children: children),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final startupTab = ref.watch(startupTabProvider).value ?? AppTab.habits;
    final weekStart = ref.watch(weekStartProvider).value ?? DateTime.monday;
    final haptics = ref.watch(hapticsProvider).value ?? true;
    final notifications = ref.watch(notificationsEnabledProvider).value ?? true;
    final reminderMode =
        ref.watch(habitReminderModeProvider).value ??
        HabitReminderMode.alarmNotification;
    final archivedHabits =
        ref
            .watch(entriesProvider)
            .value
            ?.where((e) => e.habit.archived)
            .length ??
        0;
    final notes = ref.watch(libraryProvider).value ?? const [];
    final archivedNotes = notes
        .where((e) => e.matches(Folder.archive, ''))
        .length;
    final sleepSubtitle = sleepAccess.enabled
        ? (sleepAccess.ready
              ? 'Device locking enabled'
              : 'Check lock permissions')
        : 'Countdown only · Locking off';

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _section('General', [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.layoutGrid),
                title: const Text('Startup screen'),
                subtitle: Text(startupTab.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: busy ? null : () => _pickStartupTab(startupTab),
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(LucideIcons.calendarDays),
                title: const Text('Week starts on'),
                subtitle: Text(weekStartLabel(weekStart)),
                trailing: const Icon(Icons.chevron_right),
                onTap: busy ? null : () => _pickWeekStart(weekStart),
              ),
              const Divider(height: 1),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.vibration),
                title: const Text('Haptics'),
                subtitle: const Text('Subtle vibration when completing habits'),
                value: haptics,
                onChanged: busy
                    ? null
                    : (v) => _setPref(PreferenceKey.haptics, '$v'),
              ),
            ]),
            _section('Notifications and locking', [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.notifications_active_outlined),
                title: const Text('Habit & task reminders'),
                subtitle: Text(
                  notifications ? 'Scheduled locally on this device' : 'Paused',
                ),
                value: notifications,
                onChanged: busy
                    ? null
                    : (v) => _setPref(PreferenceKey.notifications, '$v'),
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.alarm_outlined),
                title: const Text('Habit reminder mode'),
                subtitle: Text(reminderMode.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: busy
                    ? null
                    : () async {
                        final chosen = await pickHabitReminderMode(
                          context,
                          reminderMode,
                        );
                        if (chosen != null) {
                          await _setPref(
                            PreferenceKey.habitReminderMode,
                            chosen.name,
                          );
                        }
                      },
              ),
              const ReminderAccess(),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.lock_clock_outlined),
                title: const Text('Sleep timer lock permissions'),
                subtitle: Text(sleepSubtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: busy ? null : _openSleepSetup,
              ),
            ]),
            _section('Data', [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.archive_outlined),
                title: const Text('Archives'),
                subtitle: Text(
                  '$archivedHabits habits · $archivedNotes notes',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: busy
                    ? null
                    : () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const ArchivesPage(),
                        ),
                      ),
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.upload_file_outlined),
                title: const Text('Export backup (JSON)'),
                subtitle: const Text('Save habits, tasks, notes, and settings'),
                trailing: busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : null,
                onTap: busy ? null : _exportBackup,
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.download_outlined),
                title: const Text('Restore backup (JSON)'),
                subtitle: const Text('Replace current data from a backup file'),
                onTap: busy ? null : _restoreBackup,
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.delete_forever_outlined, color: Nord.red),
                title: const Text(
                  'Reset all data',
                  style: TextStyle(color: Nord.red),
                ),
                subtitle: const Text('Delete all local records and settings'),
                onTap: busy ? null : _resetAll,
              ),
            ]),
            _section('About', [
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.info_outline),
                title: Text('Kaizen'),
                subtitle: Text(
                  'Version $appVersion\nOffline-first habits, tasks, notes, and sleep timer. All data stays locally on your device.',
                ),
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.description_outlined),
                title: const Text('Open-source licenses'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Kaizen',
                  applicationVersion: appVersion,
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
