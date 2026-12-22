# Kaizen

An offline-first Android app built with Flutter for **habit tracking**, **tasks**, **notes**, and a dual-mode **Pomodoro / Sleep Timer**. No accounts, no cloud sync, and no tracking — all data stays locally on your device in SQLite.

## Download

Grab the latest APK from [GitHub Releases](https://github.com/indrajithlal/Kaizen/releases) and install `kaizen.apk` on Android.

> **Upgrading from a pre-1.0 debug build (`com.example.kaizen`)?**
> `v1.0.0` uses the final package ID `app.kaizen.android`, so Android installs it as a separate app. Export a JSON backup from **Settings → Export backup (JSON)** first, then restore it after installing `v1.0.0`.

## Features

### Habits
- Check-off, numeric count, and duration (minutes) goals with 24 icons and Nord color accents.
- Daily, selected-weekday, and flexible weekly quota schedules with preserved schedule history.
- Tap a card or its icon to mark complete/undo; long-press to reorder cleanly; use **⋯** for Skip day, Statistics, Edit, Archive, or Delete.
- Analytics dashboard with weighted consistency score, weekly/monthly consistency charts, 13-week activity heatmap, monthly completion calendar, and habit rankings.
- Local midnight rollover, current & best streaks, and subtle haptic feedback.

### Tasks
- Custom category lists with instant creation, renaming, and safe deletion (keeps tasks under **Uncategorized**).
- Priorities, deadlines, optional deadline reminders, and daily/weekly/monthly recurrence (monthly dates clamp safely in shorter months).
- Expandable inline **subtasks**: checking all subtasks automatically completes the parent task (with undo), and unchecking a subtask reopens it.
- Swipe right to complete/reopen, swipe left to confirm deletion, long-press to reorder, and filter by Today, Upcoming, or Overdue.

### Notes
- Fast offline editor with 400 ms debounced autosave, checklists, tags, pinning, colors (inputs blend seamlessly with the selected paper color), and plain-text Android sharing.
- Search across titles, bodies, checklist items, and tags; filter by tag; persistent grid/list view.
- Archive support with direct confirmed deletion in **Settings → Archives**.

### Pomodoro & Sleep Timer
- Clear 2-segment **Pomodoro / Sleep** mode selector (locked while running or paused to prevent accidental switches) with separate saved durations for each mode.
- **Pomodoro** (`15m / 25m / 45m / 60m` or custom): rings a dedicated alarm when focus ends — never locks the phone.
- **Sleep Timer** (`5m / 15m / 30m / 60m` or custom): countdown recovers from SQLite across restarts, with optional **Android device locking** configured in **Settings → Sleep timer lock permissions**.

### Reminders & Alarms
- Three selectable **Habit reminder modes** (in **Settings** or **Habit Editor**):
  - **Notification only** — standard chime without looping.
  - **Alarm notification** (default) — Android `habit_alarms` channel with `USAGE_ALARM` and `FLAG_INSISTENT`.
  - **Loud alarm** — dedicated foreground `MediaPlayer` alarm service with exclusive alarm audio focus, vibration, **Complete / Dismiss / Stop** actions, and a 5-minute safety auto-stop.
- Task deadlines stay on their own reminder channel and support completing directly from the notification (including recurring follow-ups).
- Alarms rebuild automatically on app launch, boot, app update, time/time-zone change, and exact-alarm permission grant.

### Settings & Data
- Configurable startup screen (notification taps still open their target tab), week start (**Monday / Sunday**), haptics, and in-app reminder toggle.
- Central **Archives** view for Habits and Notes (restore or permanently delete).
- Full **JSON backup & restore** via Android's Storage Access Framework (`kaizen-backup-YYYY-MM-DD.json`) with schema/type validation, atomic restore, and foreign-key integrity checks.
- Confirmed **Reset all data** (disarms any active sleep lock alarm) and **About** with open-source licenses.

## Android permissions

| Permission | Purpose |
| --- | --- |
| `POST_NOTIFICATIONS` | Habit reminders, task deadlines, countdown, and alarm controls. |
| `SCHEDULE_EXACT_ALARM` | Timely delivery for reminders, Pomodoro alarms, and Sleep locks. |
| `RECEIVE_BOOT_COMPLETED` | Rebuilds scheduled reminders after device restart. |
| `WAKE_LOCK` / `VIBRATE` | Keeps background reminder sync and alarm vibration reliable. |
| `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | Plays looping alarm audio in **Loud alarm** and **Pomodoro** modes. |
| Device Administrator (`force-lock`, optional) | Used only if you enable **Lock phone at expiry** in Sleep timer setup. Deactivate in Settings or Android settings before uninstalling. |

## Build from source

Requires Flutter (Dart `3.12.2` or newer in the 3.x series) and the Android SDK.

```sh
flutter pub get
dart run build_runner build   # only needed after editing lib/core/storage/database.dart
flutter analyze
flutter test
flutter build apk --release
```

### Release signing (optional)
1. Generate an upload keystore (never commit `.jks`, `.keystore`, or `key.properties`).
2. Copy `android/key.properties.example` to `android/key.properties` and fill in your credentials.
3. Run `flutter build apk --release` to output `build/app/outputs/flutter-apk/app-release.apk`.

Without `android/key.properties`, release builds fall back to debug signing so clones build cleanly out of the box.

## Project layout

- `lib/core/` — Nord light theme, GoRouter navigation, Drift SQLite database (`schemaVersion = 7`) and repositories.
- `lib/features/` — `habits`, `tasks`, `notes`, `timer`, `reminders`, and `settings`.
- `lib/shared/` — shared empty/error state components.
- `android/app/src/main/kotlin/com/example/kaizen/` — native channels (`MainActivity`), `SleepTimer`, `ReminderScheduler`, `ReminderReceiver`, and `HabitAlarmService`.
- `assets/fonts/` — bundled Outfit font (SIL Open Font License).

See [ROADMAP.md](ROADMAP.md) for development history and verification status.
