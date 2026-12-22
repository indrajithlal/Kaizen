package com.example.kaizen

import android.app.*
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import io.flutter.plugin.common.MethodChannel

class ReminderScheduler(private val context: Context) {
    companion object {
        const val BRIDGE = "kaizen/reminders"
        const val OPEN_TASKS = "com.example.kaizen.TASKS"
        const val OPEN_HABITS = "com.example.kaizen.HABITS"
        const val ACTION_DISMISS = "kaizen.DISMISS."
        const val MODE_NOTIFICATION = "notification"
        const val MODE_ALARM_NOTIFICATION = "alarmNotification"
        const val MODE_ALARM_LOUD = "alarmLoud"
        private const val CHANNEL = "habit_task_reminders"
        private const val ALARM_CHANNEL = "habit_alarms"
        private const val ID = 701
        var foreground: MethodChannel? = null
    }

    private val alarms = context.getSystemService(AlarmManager::class.java)
    private val notices = context.getSystemService(NotificationManager::class.java)
    private val prefs = context.getSharedPreferences("reminder_delivery", Context.MODE_PRIVATE)
    private val exact get() = Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()

    private fun alarmUri() =
        RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)

    private fun ensureChannels() {
        if (Build.VERSION.SDK_INT >= 26) {
            notices.createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    "Task deadlines",
                    NotificationManager.IMPORTANCE_DEFAULT
                )
            )
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            notices.createNotificationChannel(
                NotificationChannel(
                    ALARM_CHANNEL,
                    "Habit alarms",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Rings an alarm when a scheduled habit time arrives"
                    setSound(alarmUri(), attrs)
                    enableVibration(true)
                    vibrationPattern = longArrayOf(0, 500, 300, 500)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                }
            )
        }
    }

    private fun allowed(): Boolean {
        ensureChannels()
        return notices.areNotificationsEnabled()
    }

    private fun channelAllowed(channelId: String): Boolean {
        if (Build.VERSION.SDK_INT >= 26) {
            return notices.getNotificationChannel(channelId)?.importance != NotificationManager.IMPORTANCE_NONE
        }
        return true
    }

    fun status() = mapOf("allowed" to allowed(), "exact" to exact)

    private fun schedule(time: Long?, useAlarmClock: Boolean) {
        val alarm = PendingIntent.getBroadcast(
            context, ID,
            Intent(context, ReminderReceiver::class.java).setAction("kaizen.REMIND"),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        if (time == null) {
            alarms.cancel(alarm)
            return
        }
        if (exact) {
            try {
                if (useAlarmClock) {
                    val open = PendingIntent.getActivity(
                        context, ID,
                        Intent(context, MainActivity::class.java)
                            .setAction(OPEN_HABITS)
                            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
                    )
                    alarms.setAlarmClock(AlarmManager.AlarmClockInfo(time, open), alarm)
                    return
                }
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, alarm)
                return
            } catch (_: SecurityException) { /* Access changed during scheduling. */ }
        }
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, alarm)
    }

    fun dismiss(key: String) {
        HabitAlarmService.stop(context, onlyKey = key)
        notices.cancel(key, ID)
        val shown = prefs.getStringSet("shown", emptySet()).orEmpty().toMutableSet()
        shown.add(key)
        prefs.edit().putStringSet("shown", shown).apply()
    }

    fun apply(plan: Map<*, *>) {
        val active = (plan["active"] as List<*>).filterIsInstance<String>().toSet()
        val previous = prefs.getStringSet("shown", emptySet()).orEmpty()
        val shown = previous.intersect(active).toMutableSet()
        for (key in previous - active) {
            HabitAlarmService.stop(context, onlyKey = key)
            notices.cancel(key, ID)
        }
        val activeServiceKey = HabitAlarmService.activeKey
        if (activeServiceKey != null && activeServiceKey !in active) {
            HabitAlarmService.stop(context, onlyKey = activeServiceKey)
        }

        val mode = plan["habitReminderMode"] as? String ?: MODE_ALARM_NOTIFICATION
        val useAlarmClock = plan["nextIsHabit"] == true && mode != MODE_NOTIFICATION
        schedule((plan["next"] as? Number)?.toLong(), useAlarmClock)

        if (allowed()) {
            for (entry in plan["due"] as List<*>) {
                val row = entry as Map<*, *>
                val key = row["key"] as String
                val title = row["title"] as String
                val time = (row["time"] as Number).toLong()
                if (key in shown) continue
                val isTask = key.startsWith("task:")
                if (isTask || mode == MODE_NOTIFICATION) {
                    if (channelAllowed(CHANNEL)) {
                        postNotification(key, title, time, isTask)
                        shown.add(key)
                    }
                } else if (mode == MODE_ALARM_LOUD) {
                    val started = HabitAlarmService.start(context, key, title, time)
                    if (started) {
                        shown.add(key)
                    } else if (channelAllowed(ALARM_CHANNEL)) {
                        postAlarmNotification(key, title, time)
                        shown.add(key)
                    }
                } else if (channelAllowed(ALARM_CHANNEL)) {
                    postAlarmNotification(key, title, time)
                    shown.add(key)
                }
            }
        }
        prefs.edit().putStringSet("shown", shown).apply()
    }

    @Suppress("DEPRECATION")
    private fun postNotification(key: String, title: String, time: Long, isTask: Boolean) {
        val open = PendingIntent.getActivity(
            context, key.hashCode(),
            Intent(context, MainActivity::class.java)
                .setAction(if (isTask) OPEN_TASKS else OPEN_HABITS)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val complete = PendingIntent.getBroadcast(
            context, key.hashCode(),
            Intent(context, ReminderReceiver::class.java).setAction("kaizen.COMPLETE.$key"),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, CHANNEL)
        else Notification.Builder(context)
        val notification = builder.setSmallIcon(R.drawable.ic_reminder)
            .setContentTitle(title)
            .setContentText(if (isTask) "Task due" else "Habit reminder")
            .setCategory(Notification.CATEGORY_REMINDER)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setWhen(time).setShowWhen(true)
            .setContentIntent(open).setAutoCancel(true)
            .addAction(Notification.Action.Builder(null, "Complete", complete).build())
            .build()
        notices.notify(key, ID, notification)
    }

    @Suppress("DEPRECATION")
    private fun postAlarmNotification(key: String, title: String, time: Long) {
        val open = PendingIntent.getActivity(
            context, key.hashCode(),
            Intent(context, MainActivity::class.java)
                .setAction(OPEN_HABITS)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val complete = PendingIntent.getBroadcast(
            context, key.hashCode(),
            Intent(context, ReminderReceiver::class.java).setAction("kaizen.COMPLETE.$key"),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val dismiss = PendingIntent.getBroadcast(
            context, (ACTION_DISMISS + key).hashCode(),
            Intent(context, ReminderReceiver::class.java).setAction(ACTION_DISMISS + key),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, ALARM_CHANNEL)
        else Notification.Builder(context)
        builder.setSmallIcon(R.drawable.ic_reminder)
            .setContentTitle(title)
            .setContentText("Habit alarm · Time to start")
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setWhen(time).setShowWhen(true)
            .setContentIntent(open).setAutoCancel(true)
            .setDeleteIntent(dismiss)
            .addAction(Notification.Action.Builder(null, "Complete", complete).build())
            .addAction(Notification.Action.Builder(null, "Dismiss", dismiss).build())
        if (Build.VERSION.SDK_INT < 26) {
            builder.setPriority(Notification.PRIORITY_MAX)
                .setSound(alarmUri())
                .setVibrate(longArrayOf(0, 500, 300, 500))
        }
        val notification = builder.build()
        notification.flags = notification.flags or Notification.FLAG_INSISTENT
        notices.notify(key, ID, notification)
    }
}
