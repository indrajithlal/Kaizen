import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'theme.dart';
import '../features/habits/habits_page.dart';
import '../features/tasks/tasks_page.dart';
import '../features/notes/notes_page.dart';
import '../features/timer/timer_page.dart';
import '../features/settings/preferences.dart';

const _tabs = [
  (
    path: '/habits',
    label: 'Habits',
    icon: LucideIcons.circleCheck,
    page: HabitsPage(),
  ),
  (
    path: '/tasks',
    label: 'Tasks',
    icon: LucideIcons.listChecks,
    page: TasksPage(),
  ),
  (
    path: '/notes',
    label: 'Notes',
    icon: LucideIcons.notebookPen,
    page: NotesPage(),
  ),
  (path: '/timer', label: 'Timer', icon: LucideIcons.timer, page: TimerPage()),
];

final routerProvider = Provider<GoRouter>((ref) {
  final platformRoute =
      WidgetsBinding.instance.platformDispatcher.defaultRouteName;
  final knownPaths = {for (final tab in _tabs) tab.path};
  final initialLocation = knownPaths.contains(platformRoute)
      ? platformRoute
      : (ref.read(initialStartupTabProvider).value?.path ?? _tabs.first.path);
  final router = GoRouter(
    initialLocation: initialLocation,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) =>
            AnnotatedRegion<SystemUiOverlayStyle>(
              value: Nord.bars,
              child: Scaffold(
                body: shell,
                bottomNavigationBar: NavigationBar(
                  selectedIndex: shell.currentIndex,
                  onDestinationSelected: (index) => shell.goBranch(index),
                  destinations: [
                    for (final tab in _tabs)
                      NavigationDestination(
                        icon: Icon(tab.icon),
                        label: tab.label,
                      ),
                  ],
                ),
              ),
            ),
        branches: [
          for (final tab in _tabs)
            StatefulShellBranch(
              routes: [
                GoRoute(path: tab.path, builder: (context, state) => tab.page),
              ],
            ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
