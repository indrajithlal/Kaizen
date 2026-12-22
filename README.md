# Kaizen

An Android-first Flutter project for habit tracking, tasks, notes and a sleep timer.
See [ROADMAP.md](ROADMAP.md) for feature status. Habits, Tasks, Notes and the countdown timer work offline.

## Run on Android

Install Flutter with Dart 3.12.2 or newer in the 3.x series and configure the Android SDK.
Start an Android emulator or connect a phone with USB debugging enabled.

```sh
flutter pub get
flutter devices
flutter run -d <android-device-id>
```

## Project layout

- `lib/core` contains the Nord light theme and app router.
- `lib/features` contains a separate page for each tab.
- `lib/shared` contains reusable widgets.
- `assets/fonts` bundles Outfit under the SIL Open Font License.

The two reference screenshots are design inputs and are excluded from the app bundle.

## Local storage

Drift opens kaizen.sqlite on first use through databaseProvider. All repositories
share that connection. Preferences are stored in the same database. Habit days
use local YYYY-MM-DD dates. A schedule remains effective until the next entry.

After editing lib/core/storage/database.dart, regenerate the typed database
with `dart run build_runner build`. For schema changes, increment schemaVersion,
add a migration and test it against the preceding schema. Run `flutter test`
to exercise the file-backed database and navigation.

## Daily tracking

Tap the habit icon to complete a scheduled day or undo it. Use the options menu
to skip a day. For count and duration goals, tap the amount to enter the total
count or whole minutes. The calendar selects an earlier day for corrections.

Streaks count completed scheduled days or qualifying Monday–Sunday weeks.
An unfinished day stays open until local midnight. Skipped days neither count
nor break a daily streak. A week with fewer available days than its target is
neutral. Once a weekly target is met, additional days are optional.

## Habit analytics

Tap the chart beside the add button for an overview of active habits. Select a
habit in the ranking or choose Statistics from its options menu to see details.
Tap a calendar day to inspect its result. The charts show the last six weeks
or months, including the current period. The activity grid covers 13 weeks.

The dashboard weights each scheduled goal equally. Skips are excluded and
extra completions increase activity without inflating consistency. For weeks
that span months, completions count on their actual dates and any outstanding
weekly goals count on the latest eligible days through today. Reports reflect
saved data when opened.


## Tasks

Use the plus beside the list chips to create a list. Select a custom list and
tap the pencil to rename or delete it. Deleting a list keeps its tasks under
Uncategorized. Use the floating plus to add a task and tap a row to edit
its details or check off subtasks.

Swipe right to complete or reopen a task. Swipe left to request deletion.
Drag the handle to reorder open tasks. Upcoming starts tomorrow, Today includes
all deadlines today, and Overdue includes unfinished tasks past their deadline.

Choose a deadline to enable daily, weekly or monthly recurrence. Completion
creates one new task from the previous deadline with unchecked subtasks.
Monthly dates clamp to the last valid day in a shorter month. Undo removes
an untouched follow-up and preserves edited or completed follow-ups.
## Reminders

Choose a reminder time in the habit editor. For tasks, set a deadline and
leave Remind at deadline on. You can enable notifications and manage Android
alarm access from either editor. Reminders use a channel separate from the
sleep countdown. Android may delay delivery without exact alarm access.

Habit reminders follow local clock time and scheduled weekdays. Skipped days,
completed days, archived habits and weeks with a met goal are excluded.
Task deadlines stay tied to their saved instant. Complete marks a task done
or records the full daily habit target. Recurring tasks create their next
occurrence using the same rules as in the app.

Android rebuilds the next alarm on app launch, after boot, after a time or
time-zone change and after an update. Missed alerts less than an hour old
can be delivered on refresh. Older items remain visible in the app.


## Notes

Tap the plus to write a note. Add checklist items beneath the text, choose a
color and separate tags with commas. Changes save locally after 400 ms of
inactivity, when leaving the editor and when the app becomes inactive.
An empty new note is discarded. The share button opens Android sharing with
the title, body and checklist in plain text.

Search titles, text, checklist items or tags. Tap a tag to filter by it.
The grid/list choice persists across launches. Use the folder menu to visit
Archive or Trash. Restoring returns the note to the main library. Permanent
deletion is available only in Trash and requires confirmation.


## Screen Timeout

Choose a 5, 15, 30 or 60 minute preset, or enter a custom duration from one
second to 24 hours. The initial selection is 25 minutes. The app remembers
the last selection, including after cancellation.

A running countdown uses a saved deadline. Pausing saves the remaining
duration. When you reopen the app or return to the timer, the display catches
up and shows whether the deadline passed. Changing the system clock may
affect a running countdown.

### Android device locking

Locking is off by default. In Timer, open Sleep timer setup. Configure a
secure screen lock, grant Alarms & reminders and activate Kaizen as a device
administrator. The only requested admin policy is force-lock. Enable Lock
phone at expiry and tap Done. Notification permission is optional. Enable
it to see the ongoing countdown and tap it to open the timer.

When starting a timer, check for “Phone will lock at expiry”. Pause or cancel
to disarm it. Resume schedules a new deadline. At expiry Android calls the
private receiver even if the Flutter UI is closed. You may need your PIN,
pattern or password to unlock the device. Locking the screen does not power
off the phone or prevent a user from unlocking it.

Force-stopping the app, restarting the phone or revoking access can cancel
the alarm. A saved countdown alone never re-arms a lock. Pause and resume
to schedule it again after restoring permissions. The receiver ignores
replaced alarms and deliveries over one minute late to avoid unexpected locks.
Android may limit repeated alarms during idle mode.

To revoke access, cancel any active timer, open Sleep timer setup and tap
Remove administrator access. You can also deactivate Kaizen in Android's
device administrator settings before uninstalling.

## Settings and data

Tap the gear icon in any tab header to open Settings. Choose the startup
screen for future launches (notification taps still open their target tab),
switch week start between Monday and Sunday, toggle haptic feedback, pause
or enable habit and task reminders, and choose the **Habit reminder mode**:

- **Notification only** — standard notification chime without looping.
- **Alarm notification** (default) — Android alarm channel with `FLAG_INSISTENT`.
- **Loud alarm** — dedicated foreground `MediaPlayer` alarm service on
  `USAGE_ALARM` with vibration, audio focus, Stop/Complete controls and a
  5-minute auto-stop safety timeout.

Settings also links directly to Android notification, exact alarm and sleep
timer lock permissions.

Open Archives to restore or permanently delete archived habits and archived
notes (direct confirmed deletion, no trash step required). Export backup (JSON)
saves all tables and settings through Android's file picker
(`kaizen-backup-YYYY-MM-DD.json`). Restore validates the file, checks
foreign-key integrity and replaces existing data atomically after confirmation
while disarming any active sleep lock alarm. Reset all data requires
acknowledging the confirmation dialog before clearing all local tables and
disarming any active lock alarm. About displays the app version and
open-source licenses.

## Timer modes (Pomodoro & Sleep)

The Timer tab provides a 2-segment **Pomodoro / Sleep** selector (locked while
a timer is running or paused). Each mode remembers its own last duration:

- **Pomodoro** (blue accent, `15m / 25m / 45m / 60m`) never locks the phone
  and rings an alarm via the foreground alarm service when focus ends.
- **Sleep** (slate/purple accent, `5m / 15m / 30m / 60m`) optionally locks the
  device when configured in **Settings → Sleep timer lock permissions**.

## Release build (GitHub Releases)

The Android package ID is `app.kaizen.android` (`1.0.0+1`). Upgrading from
pre-1.0 `com.example.kaizen` debug builds installs as a separate app, so export
a JSON backup first if you want to carry data over.

1. (Recommended) Generate an upload keystore and copy
   `android/key.properties.example` to `android/key.properties` (gitignored).
   Without `android/key.properties`, release builds fall back to debug signing.
2. Build the release APK:
   ```sh
   flutter analyze
   flutter test
   flutter build apk --release
   ```
3. Attach `build/app/outputs/flutter-apk/app-release.apk` to a GitHub Release
   (e.g. tag `v1.0.0`).

