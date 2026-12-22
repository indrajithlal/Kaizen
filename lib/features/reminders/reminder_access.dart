import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/theme.dart';
import '../settings/preferences.dart';
import 'service.dart';

Future<HabitReminderMode?> pickHabitReminderMode(
  BuildContext context,
  HabitReminderMode current,
) => showModalBottomSheet<HabitReminderMode>(
  context: context,
  showDragHandle: true,
  useSafeArea: true,
  builder: (context) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Text(
            'Habit reminder mode',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        for (final mode in HabitReminderMode.values)
          ListTile(
            title: Text(mode.label),
            subtitle: Text(mode.description),
            trailing: mode == current
                ? const Icon(Icons.check, color: Nord.blue)
                : null,
            onTap: () => Navigator.pop(context, mode),
          ),
      ],
    ),
  ),
);

class ReminderAccess extends StatefulWidget {
  const ReminderAccess({super.key});
  @override
  State<ReminderAccess> createState() => _Access();
}

class _Access extends State<ReminderAccess> {
  late final AppLifecycleListener listener;
  bool? allowed;
  bool exact = false;
  @override
  void initState() {
    super.initState();
    listener = AppLifecycleListener(onResume: check);
    check();
  }

  @override
  void dispose() {
    listener.dispose();
    super.dispose();
  }

  Future<void> check([String method = 'status']) async {
    if (!Platform.isAndroid) return;
    try {
      final result = await reminderChannel.invokeMapMethod<String, bool>(
        method,
      );
      if (mounted) {
        setState(() {
          allowed = result?['allowed'];
          exact = result?['exact'] ?? false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => allowed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (allowed == null) return const SizedBox.shrink();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.notifications_outlined),
      title: Text(allowed! ? 'Notifications enabled' : 'Notifications are off'),
      subtitle: Text(
        !allowed!
            ? 'Allow Kaizen to send reminders.'
            : exact
            ? 'Scheduled with Android alarms.'
            : 'Android may delay reminders without exact alarm access.',
      ),
      trailing: TextButton(
        onPressed: () => check(allowed! && !exact ? 'exact' : 'notifications'),
        child: Text(
          !allowed!
              ? 'Enable'
              : exact
              ? 'Manage'
              : 'Set up',
        ),
      ),
    );
  }
}
