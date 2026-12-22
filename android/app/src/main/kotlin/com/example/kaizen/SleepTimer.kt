package com.example.kaizen

import android.app.*
import android.app.admin.DeviceAdminReceiver
import android.app.admin.DevicePolicyManager
import android.content.*
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.util.Log
import java.util.UUID

class SleepAdmin : DeviceAdminReceiver() {
    override fun onDisabled(context: Context, intent: Intent) {
        SleepTimer(context).disable()
    }
}

class SleepReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        SleepTimer(context).expire(intent.action)
    }
}

class SleepTimer(private val context: Context) {
    companion object {
        const val OPEN = "com.example.kaizen.OPEN_TIMER"
        const val CHANNEL = "sleep_countdown"
        const val MODE_SLEEP = "sleep"
        const val MODE_POMODORO = "pomodoro"
        private const val ALARM_CHANNEL = "habit_alarms"
        private const val ID = 601
    }

    private val prefs = context.getSharedPreferences("sleep_alarm", Context.MODE_PRIVATE)
    private val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
    private val policy = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
    private val notices = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    val admin = ComponentName(context, SleepAdmin::class.java)
    private val secure get() = (context.getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager).isDeviceSecure
    private val exact get() = Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()
    private val active get() = policy.isAdminActive(admin)
    private val ready get() = secure && exact && active
    private val enabled get() = prefs.getBoolean("enabled", false)
    private val token get() = prefs.getString("token", null)

    private fun notifications(): Boolean {
        if (Build.VERSION.SDK_INT >= 26) {
            notices.createNotificationChannel(NotificationChannel(
                CHANNEL, "Sleep countdown", NotificationManager.IMPORTANCE_LOW
            ))
            if (notices.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) return false
        }
        return notices.areNotificationsEnabled()
    }

    private fun pending(key: String, flags: Int): PendingIntent? =
        PendingIntent.getBroadcast(context, ID,
            Intent(context, SleepReceiver::class.java).setAction(key),
            flags or PendingIntent.FLAG_IMMUTABLE)

    fun status(): Map<String, Any> {
        val scheduled = token?.let { pending(it, PendingIntent.FLAG_NO_CREATE) != null } == true
        val mode = prefs.getString("mode", MODE_SLEEP) ?: MODE_SLEEP
        val pomodoroRinging = HabitAlarmService.activeKey?.startsWith("pomodoro:") == true
        return mapOf(
            "secure" to secure,
            "admin" to active,
            "exact" to exact,
            "notifications" to notifications(),
            "enabled" to enabled,
            "pomodoroRinging" to pomodoroRinging,
            "armedUntil" to if (scheduled && mode == MODE_SLEEP && ready && prefs.getBoolean("lock", false))
                prefs.getLong("end", 0L) else 0L
        )
    }

    fun enable(value: Boolean) {
        if (value) check(ready) { "Complete lock setup first" }
        if (!value && enabled) cancel()
        check(prefs.edit().putBoolean("enabled", value).commit())
    }

    fun disable() {
        enable(false)
    }

    fun cancel() {
        val old = token
        check(prefs.edit().remove("token").remove("end").remove("lock").remove("mode").commit())
        old?.let { pending(it, PendingIntent.FLAG_NO_CREATE) }?.let {
            alarms.cancel(it)
            it.cancel()
        }
        notices.cancel(ID)
        if (HabitAlarmService.activeKey?.startsWith("pomodoro:") == true) {
            HabitAlarmService.stop(context)
        }
    }

    fun schedule(end: Long, lock: Boolean, mode: String = MODE_SLEEP) {
        check(end > System.currentTimeMillis()) { "Timer expired" }
        val isPomodoro = mode == MODE_POMODORO
        val actualLock = !isPomodoro && lock
        if (!isPomodoro) {
            check(actualLock == enabled && (!actualLock || ready)) { "Check sleep timer permissions" }
        }
        cancel()
        val key = UUID.randomUUID().toString()
        val operation = checkNotNull(pending(key, PendingIntent.FLAG_UPDATE_CURRENT))
        check(
            prefs.edit()
                .putString("token", key)
                .putLong("end", end)
                .putBoolean("lock", actualLock)
                .putString("mode", if (isPomodoro) MODE_POMODORO else MODE_SLEEP)
                .commit()
        )
        try {
            if (isPomodoro && exact) {
                val open = PendingIntent.getActivity(
                    context, ID,
                    Intent(context, MainActivity::class.java).setAction(OPEN)
                        .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                alarms.setAlarmClock(AlarmManager.AlarmClockInfo(end, open), operation)
            } else if (exact) {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, end, operation)
            } else {
                alarms.setAndAllowWhileIdle(AlarmManager.RTC, end, operation)
            }
            if (notifications()) showCountdown(end, actualLock, isPomodoro)
        } catch (e: Exception) {
            cancel()
            throw e
        }
    }

    @Suppress("DEPRECATION")
    private fun showCountdown(end: Long, lock: Boolean, isPomodoro: Boolean) {
        val open = PendingIntent.getActivity(context, ID,
            Intent(context, MainActivity::class.java).setAction(OPEN)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(context, CHANNEL).setTimeoutAfter((end - System.currentTimeMillis()).coerceAtLeast(1))
        } else Notification.Builder(context)
        val title = when {
            isPomodoro -> "Kaizen · Pomodoro timer"
            lock -> "Kaizen · Phone locks when time is up"
            else -> "Kaizen · Sleep countdown"
        }
        val subtitle = if (isPomodoro) "Alarm rings when focus ends" else "Tap to manage timer"
        notices.notify(ID, builder.setSmallIcon(R.drawable.ic_sleep)
            .setContentTitle(title)
            .setContentText(subtitle).setContentIntent(open)
            .setWhen(end).setUsesChronometer(true).setChronometerCountDown(true)
            .setOnlyAlertOnce(true).setOngoing(true).build())
    }

    @Suppress("DEPRECATION")
    private fun postPomodoroFallbackNotification(key: String, end: Long) {
        if (Build.VERSION.SDK_INT >= 26) {
            val sound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            notices.createNotificationChannel(
                NotificationChannel(
                    ALARM_CHANNEL, "Habit alarms", NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    setSound(sound, attrs)
                    enableVibration(true)
                    vibrationPattern = longArrayOf(0, 500, 300, 500)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                }
            )
        }
        val open = PendingIntent.getActivity(
            context, ID,
            Intent(context, MainActivity::class.java).setAction(OPEN)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val dismiss = PendingIntent.getBroadcast(
            context, (ReminderScheduler.ACTION_DISMISS + key).hashCode(),
            Intent(context, ReminderReceiver::class.java)
                .setAction(ReminderScheduler.ACTION_DISMISS + key),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, ALARM_CHANNEL)
        else Notification.Builder(context)
        builder.setSmallIcon(R.drawable.ic_reminder)
            .setContentTitle("Pomodoro complete")
            .setContentText("Time is up · Tap Stop to silence")
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setWhen(end).setShowWhen(true)
            .setContentIntent(open).setAutoCancel(true)
            .setDeleteIntent(dismiss)
            .addAction(Notification.Action.Builder(null, "Stop", dismiss).build())
        val notification = builder.build()
        notification.flags = notification.flags or Notification.FLAG_INSISTENT
        notices.notify(key, ID, notification)
    }

    fun expire(key: String?) {
        // Main-thread receiver and channel calls share one process. A superseded
        // delivery must never consume a newer timer or lock the device.
        if (key == null || key != token) return
        val end = prefs.getLong("end", 0L)
        val late = System.currentTimeMillis() - end
        val lock = enabled && prefs.getBoolean("lock", false)
        val mode = prefs.getString("mode", MODE_SLEEP) ?: MODE_SLEEP
        cancel()
        if (late !in 0L..60000L) return
        if (mode == MODE_POMODORO) {
            val alarmKey = "pomodoro:$key"
            val started = HabitAlarmService.start(
                context, alarmKey, "Pomodoro complete", end, isPomodoro = true
            )
            if (!started) {
                postPomodoroFallbackNotification(alarmKey, end)
            }
            Log.i("KaizenSleep", "Pomodoro alarm triggered")
            return
        }
        if (!lock || !ready) return
        try {
            policy.lockNow()
            Log.i("KaizenSleep", "Scheduled device lock requested")
        } catch (e: SecurityException) {
            Log.w("KaizenSleep", "Device admin access changed before expiry")
        }
    }
}
