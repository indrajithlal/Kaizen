import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final sleepBridgeProvider = Provider((ref) => const SleepBridge());

class SleepAccess {
  const SleepAccess({
    this.secure = false,
    this.admin = false,
    this.exact = false,
    this.notifications = false,
    this.enabled = false,
    this.pomodoroRinging = false,
    this.armedUntil = 0,
  });
  final bool secure, admin, exact, notifications, enabled, pomodoroRinging;
  final int armedUntil;
  bool get ready => secure && admin && exact;
  bool armed(DateTime? deadline) =>
      enabled &&
      ready &&
      deadline != null &&
      deadline.millisecondsSinceEpoch == armedUntil;
}

class SleepBridge {
  const SleepBridge();
  static const channel = MethodChannel('kaizen/sleep');
  Future<SleepAccess> call(String method, [Object? args]) async {
    final data = await channel.invokeMapMethod<String, dynamic>(method, args);
    if (data == null) throw StateError('Missing timer status');
    return SleepAccess(
      secure: data['secure'] == true,
      admin: data['admin'] == true,
      exact: data['exact'] == true,
      notifications: data['notifications'] == true,
      enabled: data['enabled'] == true,
      pomodoroRinging: data['pomodoroRinging'] == true,
      armedUntil: data['armedUntil'] as int? ?? 0,
    );
  }

  Future<SleepAccess> schedule(
    DateTime end,
    bool lock, {
    String mode = 'sleep',
  }) => call('schedule', {
    'end': end.millisecondsSinceEpoch,
    'lock': lock,
    'mode': mode,
  });
}

class SleepSetup extends ConsumerStatefulWidget {
  const SleepSetup({super.key, required this.access});
  final SleepAccess access;
  @override
  ConsumerState<SleepSetup> createState() => _SetupState();
}

class _SetupState extends ConsumerState<SleepSetup> {
  late SleepAccess access = widget.access;
  late final AppLifecycleListener listener;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    listener = AppLifecycleListener(onResume: () => request('status'));
  }

  @override
  void dispose() {
    listener.dispose();
    super.dispose();
  }

  Future<void> request(String method, [Object? value]) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final result = await ref.read(sleepBridgeProvider).call(method, value);
      if (mounted) setState(() => access = result);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update access. Check Android settings.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget permission(String key, String name, bool granted, String detail) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(name),
        subtitle: Text(detail),
        trailing: granted
            ? const Icon(Icons.check_circle_outline)
            : TextButton(
                onPressed: busy ? null : () => request('setup', key),
                child: const Text('Set up'),
              ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Sleep timer setup'),
      actions: [
        IconButton(
          tooltip: 'Refresh access',
          onPressed: busy ? null : () => request('status'),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text(
            'Lock when time is up',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 10),
          const Text(
            'Kaizen can turn off the screen and lock this phone even while another app is open. You may need your PIN, pattern or password to unlock it.',
          ),
          permission(
            'secure',
            'Screen lock',
            access.secure,
            'Set a PIN, pattern or password in Android.',
          ),
          permission(
            'exact',
            'Alarms & reminders',
            access.exact,
            'Allow the timer to run at its deadline.',
          ),
          permission(
            'admin',
            'Device administrator',
            access.admin,
            'Kaizen requests only the ability to lock the screen.',
          ),
          permission(
            'notifications',
            'Countdown notification',
            access.notifications,
            'Optional. Show time remaining in the notification shade.',
          ),
          const Divider(),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Lock phone at expiry'),
            value: access.enabled,
            onChanged: busy || !access.ready && !access.enabled
                ? null
                : (v) => request('enable', v),
          ),
          if (access.admin)
            TextButton(
              onPressed: busy
                  ? null
                  : () async {
                      await request('setup', 'remove');
                      if (mounted) await request('status');
                    },
              child: const Text('Remove administrator access'),
            ),
          FilledButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    ),
  );
}
