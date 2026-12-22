import 'features/reminders/service.dart';
import 'features/settings/preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/router.dart';
import 'core/theme.dart';

@pragma('vm:entry-point')
Future<void> reminderMain() => processBackgroundReminder();

void main() => runApp(const ProviderScope(child: KaizenApp()));

class KaizenApp extends ConsumerWidget {
  const KaizenApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(remindersServiceProvider);
    final startup = ref.watch(initialStartupTabProvider);
    if (startup.isLoading) {
      return MaterialApp(
        title: 'Kaizen',
        debugShowCheckedModeBanner: false,
        theme: nordTheme,
        home: const Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }
    return MaterialApp.router(
      title: 'Kaizen',
      debugShowCheckedModeBanner: false,
      theme: nordTheme,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
