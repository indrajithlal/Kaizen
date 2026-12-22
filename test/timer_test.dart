import 'package:kaizen/features/timer/sleep_access.dart';
import 'dart:io';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaizen/core/storage/database.dart';
import 'package:kaizen/core/storage/repositories.dart';
import 'package:kaizen/features/timer/countdown.dart';
import 'package:kaizen/features/timer/duration_picker.dart';
import 'package:kaizen/features/timer/timer_page.dart';

void main() {
  test('formats minute, hour and 24-hour durations', () {
    expect(timerText(1), '00:01');
    expect(timerText(3600), '01:00:00');
    expect(timerText(86400), '24:00:00');
  });

  test(
    'file-backed running and paused timers survive restarts and expire offline',
    () async {
      final dir = Directory.systemTemp.createTempSync('timer-');
      final file = File('${dir.path}/kaizen.sqlite');
      var db = AppDatabase(NativeDatabase(file));
      addTearDown(() async {
        await db.close();
        await dir.delete(recursive: true);
      });
      var store = CountdownStore(db);
      Future<void> reopen() async {
        await db.close();
        db = AppDatabase(NativeDatabase(file));
        store = CountdownStore(db);
      }

      final start = DateTime(2026, 12, 31, 23, 59, 59, 823);
      await store.save(const Countdown.ready(60).start(start));
      await reopen();
      final later = start.add(const Duration(milliseconds: 1250));
      final running = await store.load(later);
      expect(running.remaining(later), 58750);
      await store.save(running.pause(later));
      await reopen();
      final next = later.add(const Duration(hours: 6));
      final paused = await store.load(next);
      expect(paused.phase(next), TimerPhase.paused);
      expect(paused.remaining(next), 58750);
      await store.save(paused.resume(next));
      await reopen();
      final expiry = next.add(const Duration(milliseconds: 58750));
      expect(
        (await store.load(
          expiry.subtract(const Duration(milliseconds: 1)),
        )).remaining(expiry.subtract(const Duration(milliseconds: 1))),
        1,
      );
      final done = await store.load(expiry);
      expect(done.phase(expiry), TimerPhase.finished);
      expect(
        (await db.select(db.timerSessions).getSingle()).status,
        'finished',
      );
      await store.save(done.cancel());
      await reopen();
      final ready = await store.load(expiry);
      expect(ready.seconds, 60);
      expect(ready.phase(expiry), TimerPhase.ready);
      expect(await db.select(db.timerSessions).get(), isEmpty);
    },
  );

  testWidgets(
    'compact timer presets, custom validation, pause, resume and restart',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final calls = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SleepBridge.channel, (call) async {
        if (call.method != 'status') calls.add(call.method);
        final end = call.method == 'schedule' ? call.arguments['end'] : 0;
        if (call.method == 'schedule') expect(call.arguments['lock'], true);
        return {
          'enabled': true,
          'secure': true,
          'admin': true,
          'exact': true,
          'armedUntil': end,
        };
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SleepBridge.channel, null),
      );
      var now = DateTime(2026);
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            timerClockProvider.overrideWithValue(() => now),
          ],
          child: const MaterialApp(home: TimerPage()),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String text) async {
        final f = find.text(text);
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      expect(find.text('25:00'), findsOneWidget);
      await tap('5m');
      expect(find.text('05:00'), findsOneWidget);
      await tap('Custom duration');
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(1), '0');
      await tap('Set duration');
      expect(find.textContaining('24 hours'), findsOneWidget);
      await tester.enterText(fields.at(2), '60');
      await tap('Set duration');
      expect(find.textContaining('below 60'), findsOneWidget);
      await tester.enterText(fields.at(2), '10');
      await tap('Set duration');
      await tap('Start timer');
      expect(find.text('Phone will lock at expiry'), findsOneWidget);
      now = now.add(const Duration(seconds: 3));
      await tester.pump(const Duration(seconds: 3));
      await tap('Pause');
      expect(find.text('00:07'), findsOneWidget);
      now = now.add(const Duration(hours: 1));
      await tap('Resume');
      expect(find.text('00:07'), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = now.add(const Duration(seconds: 9));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('00:00'), findsOneWidget);
      await tap('Start again');
      await tap('Cancel timer');
      expect(calls, ['schedule', 'cancel', 'schedule', 'schedule', 'cancel']);
      expect(find.text('00:10'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await db.close();
    },
  );

  testWidgets(
    'Pomodoro mode alarms without locking and remembers separate duration',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final scheduled = <Map<String, dynamic>>[];
      var ringing = false;
      var cancelled = 0;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SleepBridge.channel, (call) async {
        if (call.method == 'schedule') {
          scheduled.add(Map<String, dynamic>.from(call.arguments as Map));
        } else if (call.method == 'cancel') {
          cancelled++;
          ringing = false;
        }
        return {
          'enabled': true,
          'secure': true,
          'admin': true,
          'exact': true,
          'notifications': true,
          'pomodoroRinging': ringing,
          'armedUntil': 0,
        };
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SleepBridge.channel, null),
      );

      var now = DateTime(2026, 1, 1, 9, 0);
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            timerClockProvider.overrideWithValue(() => now),
          ],
          child: const MaterialApp(home: TimerPage()),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String text) async {
        final f = find.text(text);
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      // No setup button on TimerPage.
      expect(find.text('Sleep timer setup'), findsNothing);
      // Set Sleep duration to 5m first.
      await tap('5m');
      expect(find.text('05:00'), findsOneWidget);

      // Switch to Pomodoro mode — distinct title, banner, and default 25m duration.
      await tap('Pomodoro');
      expect(find.text('Pomodoro'), findsWidgets);
      expect(find.text('Rings an alarm when focus ends'), findsOneWidget);
      expect(find.text('25:00'), findsOneWidget);
      await tap('45m');
      expect(find.text('45:00'), findsOneWidget);

      // Even though Sleep locking is enabled & ready, Pomodoro never arms device lock.
      await tap('Start timer');
      expect(scheduled.single['mode'], 'pomodoro');
      expect(scheduled.single['lock'], false);
      expect(find.text('Cancel timer to switch mode'), findsOneWidget);

      // Simulate alarm ringing after expiry on resume.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 46));
      ringing = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Stop alarm'), findsOneWidget);
      await tap('Stop alarm');
      expect(cancelled, 1);

      // Switching back to Sleep restores its saved 5m duration.
      await tap('Sleep');
      expect(find.text('05:00'), findsOneWidget);
      expect(find.text('Screen Timeout'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await db.close();
    },
  );
}
