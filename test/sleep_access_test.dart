import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kaizen/core/storage/database.dart';
import 'package:kaizen/core/storage/repositories.dart';
import 'package:kaizen/features/timer/sleep_access.dart';
import 'package:kaizen/features/timer/timer_page.dart';

void main() {
  test('lock status requires every permission and the same deadline', () {
    final deadline = DateTime.fromMillisecondsSinceEpoch(1000);
    for (final missing in ['admin', 'exact', 'secure', 'enabled', 'none']) {
      final access = SleepAccess(
        secure: missing != 'secure',
        exact: missing != 'exact',
        admin: missing != 'admin',
        enabled: missing != 'enabled',
        armedUntil: 1000,
      );
      expect(access.armed(deadline), missing == 'none');
      expect(access.armed(deadline.add(const Duration(seconds: 1))), false);
      expect(access.armed(null), false);
    }
  });

  testWidgets(
    'failed native scheduling rolls back and countdown-only never asks to lock',
    (tester) async {
      final db = AppDatabase(
        DatabaseConnection(
          NativeDatabase.memory(),
          closeStreamsSynchronously: true,
        ),
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      var reject = true;
      final calls = <bool>[];
      messenger.setMockMethodCallHandler(SleepBridge.channel, (call) async {
        if (call.method == 'schedule') {
          calls.add(call.arguments['lock'] as bool);
          if (reject) {
            throw PlatformException(code: 'SLEEP_TIMER');
          }
        }
        return {
          'enabled': false,
          'secure': true,
          'exact': false,
          'admin': false,
        };
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SleepBridge.channel, null),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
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

      expect(find.text('Sleep timer setup'), findsNothing);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tap('Sleep timer lock permissions');
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
        isNull,
      );
      await tap('Done');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap('Start timer');
      expect(await db.select(db.timerSessions).get(), isEmpty);
      expect(find.textContaining('Timer update failed'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      reject = false;
      await tap('Start timer');
      expect(calls, [false, false]);
      expect(find.textContaining('Lock not armed'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await db.close();
    },
  );
}
