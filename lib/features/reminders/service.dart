import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/storage/database.dart';
import '../../core/storage/repositories.dart';
import 'planner.dart';

const reminderChannel = MethodChannel('kaizen/reminders');

final remindersServiceProvider = Provider<void>((ref) {
  if (!Platform.isAndroid) return;
  final db = ref.watch(databaseProvider);
  final planner = ReminderPlanner(db);
  var closed = false;
  Future<void> tail = Future.value();
  Future<void> sync([String? action]) {
    final run = tail.then((_) async {
      if (closed) return;
      final plan = await planner.plan(DateTime.now(), complete: action);
      if (!closed) {
        await reminderChannel.invokeMethod<void>('apply', plan.toMap());
      }
    });
    tail = run.catchError((Object error) {
      debugPrint('Reminder sync failed: $error');
    });
    return run;
  }

  reminderChannel.setMethodCallHandler((call) async {
    if (call.method == 'refresh') await sync(call.arguments as String?);
  });
  final lifecycle = AppLifecycleListener(
    onResume: () {
      sync().ignore();
    },
  );
  final sub = db
      .customSelect(
        'SELECT 1',
        readsFrom: {
          db.tasks,
          db.habits,
          db.reminders,
          db.habitSchedules,
          db.habitLogs,
          db.preferences,
        },
      )
      .watch()
      .listen((_) {
        sync().ignore();
      });
  ref.onDispose(() {
    closed = true;
    lifecycle.dispose();
    sub.cancel();
    reminderChannel.setMethodCallHandler(null);
  });
});

Future<void> processBackgroundReminder() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = AppDatabase();
  try {
    final action = await reminderChannel.invokeMethod<String>('action');
    final plan = await ReminderPlanner(
      db,
    ).plan(DateTime.now(), complete: action);
    await reminderChannel.invokeMethod<void>('apply', plan.toMap());
  } finally {
    await db.close();
    await reminderChannel.invokeMethod<void>('finished');
  }
}
