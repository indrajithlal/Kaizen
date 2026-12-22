# Kaizen · Android roadmap

Android only. Keep the app offline-first and Habits as the default tab.
Preserve the two original Grit references under assets/.

Progress: 10/10 phases complete. v1.0.0 release APK ready for GitHub Releases.

## Phase 1 — Foundation and design (complete)
- [x] Android launcher name and feature-based project structure
- [x] Riverpod scope and GoRouter with independent tab navigation stacks
- [x] Nord light palette, bundled Outfit typography and Lucide icons
- [x] Shared section layout, rounded cards and Android system bar styling
- [x] Habits, Tasks, Notes and Screen Timeout placeholders
- [x] Static analysis and compact-screen navigation test passed
- [x] Android debug APK built with Gradle 9.7.1

## Phase 2 — Offline storage (complete)
- [x] Configure Drift, SQLite and migration tests
- [x] Define habits, schedules, logs, tasks, lists, subtasks, notes, tags, timers and reminders
- [x] Add repositories, Riverpod providers and preferences
- [x] Test persistence across database restarts using a temporary SQLite file
- [x] Static analysis, four automated tests and Android debug build passed

## Phase 3 — Habits (implementation complete)
- [x] 3A · Build habit cards, creation, editing, icons, colors, schedules and reminder settings
- [x] 3A · Reorder, archive, restore and confirm deletion of habits
- [x] 3A · Save daily, selected-day and weekly schedules with start dates and reminder times. Notification delivery implemented in Phase 7.
- [x] 3A · Static analysis, six tests and Android debug build passed. Physical device checks pending.
- [x] 3B · Completion, undo, daily progress, skips and historical edits
- [x] 3B · Numeric and duration goals, local midnight rollover, current and best streaks, animations and haptics
- [x] 3B · Preserve past goals in schedule history with a schema v3 migration
- [x] 3B · Static analysis, 11 automated tests and Android debug APK passed
- [ ] Device verification · Check midnight rollover, resume and haptics on Android hardware
- [x] 3C · Individual reports, monthly completion calendar and 13-week activity heatmap
- [x] 3C · Weekly and monthly consistency charts, weighted dashboard and habit rankings
- [x] 3C · Static analysis, 14 automated tests including compact-screen navigation and Android debug build passed

## Phase 4 — Tasks (complete)
- [x] Category chips, lists, grouped rows, editing, reordering and completion with undo
- [x] Priorities, deadlines, subtasks, recurrence, filters and collapsible history
- [x] Swipe actions, confirmed deletion and list management that preserves tasks
- [x] Schema v4 migration, static analysis, 20 automated tests and Android debug build passed
- [ ] Device verification · Check drag handles and swipe gestures on Android hardware

## Phase 5 — Notes (complete)
- [x] Autosaving editor, search, pins, grid and list views
- [x] Colors, checklists, tags, Android plain-text sharing, archive, trash and restore
- [x] Schema v5 migration, static analysis, 23 automated tests and Android debug build passed
- [ ] Device verification · Check the native Android share sheet and background autosave

## Phase 6 — Screen Timeout (complete)
- [x] 6A · Countdown ring, presets, custom duration, pause, resume, cancel and restart
- [x] 6A · Restore the last duration and recover running, paused and expired timers from SQLite
- [x] 6A · Schema v6 migration, static analysis, 27 automated tests and Android debug build passed
- [x] Device verification · Reopened the saved timer and verified background operation on Android 13
- [x] 6B · Kotlin channel, device admin onboarding, secure lock and permission checks
- [x] 6B · AlarmManager scheduling, private receiver, countdown notification and disarming on pause or cancel
- [x] 6B · Static analysis, 29 automated tests, Android debug build and installation on Android 13
- [x] 6B · Physical Android 13 test passed. A 20-second timer posted a notification, locked the phone from the home screen and cleared its notification and alarm. Android reported device_admin sleep and secure keyguard.

## Phase 7 — Reminders (implementation complete)
- [x] Notification permissions, task deadline opt-out, habit schedules, recurrence and completion actions
- [x] Schema v7 migration, static analysis, 34 automated tests and Android debug builds
- [x] Restore reminders on boot, app update, clock or time zone change, and exact alarm access grant
- [x] Android 13 phone test · Installed the ARM64 build, verified a scheduled task alert with the app process stopped, completed it from the notification and confirmed cleanup
- [ ] Device verification · Reboot and time zone change scenarios remain untested on hardware

## Phase 8 — Settings and data (implementation complete)
- [x] Startup screen, week start, haptics, notifications and lock permissions
- [x] Archives, JSON backup and restore, confirmed reset and About
- [x] Android Storage Access Framework JSON picker bridge, static analysis, 40 automated tests and Android debug build passed
- [ ] Device verification · Check JSON export/restore via Android file picker, startup tab relaunch and reset on hardware

## Phase 9 — Polish (implementation complete)
- [x] Compare against references, refine transitions, dialogs, sheets and empty/error states
- [x] Check accessibility and Android screen sizes, add launcher icon and splash
- [x] Static analysis, 46 automated tests (including WCAG contrast, compact 1.3x, phone 1.5x and landscape layouts) and Android debug build passed
- [ ] Device verification · Check launcher icon, Android 12+ splash, themed icon, large system fonts and transitions on hardware

## Phase 10 — Release (GitHub release ready)
- [x] Test migrations, streak edge cases (leap day, year boundary, Sunday start), reminders, subtasks, backup and larger habit history (52 automated tests)
- [x] Finalize application ID (`app.kaizen.android`), version (`1.0.0+1`), ProGuard keep rules and optional `android/key.properties` release signing (`key.properties.example`)
- [x] Static analysis (`0 issues`), 52/52 tests and universal Android release APK (`build/app/outputs/flutter-apk/app-release.apk`, 61.1 MB) built
- [ ] Optional · Run `flutter doctor` / fix local NDK symbol stripping if producing an `.aab` (`bundleRelease` failed to strip native debug symbols locally; `.aab` is not needed for GitHub Release APK distribution)
- [ ] Optional · Create a local upload keystore (`android/key.properties`, gitignored) before publishing signed GitHub Release APKs
- [ ] Device verification · Check reboot, time zone change, JSON backup/restore, Pomodoro/loud habit alarms and release APK smoke test on Android hardware

## Checks for each phase
Run `flutter analyze`, `flutter test` and `flutter build apk --debug`.
Record device-only checks separately from automated widget tests.













