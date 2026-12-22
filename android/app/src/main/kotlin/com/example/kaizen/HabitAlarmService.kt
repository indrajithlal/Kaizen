package com.example.kaizen

import android.app.*
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.*
import android.util.Log

class HabitAlarmService : Service() {
    companion object {
        const val SERVICE_CHANNEL = "habit_alarm_service"
        const val NOTIFICATION_ID = 702
        const val EXTRA_KEY = "key"
        const val EXTRA_TITLE = "title"
        const val EXTRA_TIME = "time"
        const val EXTRA_IS_POMODORO = "isPomodoro"
        private const val AUTO_STOP_MS = 5 * 60 * 1000L

        @Volatile
        var activeKey: String? = null

        fun start(
            context: Context,
            key: String,
            title: String,
            time: Long,
            isPomodoro: Boolean = false
        ): Boolean {
            val intent = Intent(context, HabitAlarmService::class.java)
                .putExtra(EXTRA_KEY, key)
                .putExtra(EXTRA_TITLE, title)
                .putExtra(EXTRA_TIME, time)
                .putExtra(EXTRA_IS_POMODORO, isPomodoro)
            return try {
                if (Build.VERSION.SDK_INT >= 26) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
                true
            } catch (e: Exception) {
                Log.w("KaizenAlarm", "Could not start foreground alarm service", e)
                false
            }
        }

        fun stop(context: Context, onlyKey: String? = null) {
            if (onlyKey != null && activeKey != null && activeKey != onlyKey) return
            context.stopService(Intent(context, HabitAlarmService::class.java))
        }
    }

    private var player: MediaPlayer? = null
    private var vibrator: Vibrator? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var audioManager: AudioManager? = null
    private var focusRequest: AudioFocusRequest? = null
    private val handler = Handler(Looper.getMainLooper())
    private val autoStop = Runnable {
        Log.i("KaizenAlarm", "Auto-stopping unanswered loud habit alarm")
        stopSelf()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun ensureServiceChannel() {
        if (Build.VERSION.SDK_INT >= 26) {
            val notices = getSystemService(NotificationManager::class.java)
            notices.createNotificationChannel(
                NotificationChannel(
                    SERVICE_CHANNEL,
                    "Active loud habit alarm",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "Displayed while a loud habit alarm is ringing"
                    setSound(null, null)
                    enableVibration(false)
                    lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                }
            )
        }
    }

    @Suppress("DEPRECATION")
    private fun buildNotification(
        key: String,
        title: String,
        time: Long,
        isPomodoro: Boolean
    ): Notification {
        val open = PendingIntent.getActivity(
            this, NOTIFICATION_ID,
            Intent(this, MainActivity::class.java)
                .setAction(if (isPomodoro) SleepTimer.OPEN else ReminderScheduler.OPEN_HABITS)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val dismiss = PendingIntent.getBroadcast(
            this, (ReminderScheduler.ACTION_DISMISS + key).hashCode(),
            Intent(this, ReminderReceiver::class.java)
                .setAction(ReminderScheduler.ACTION_DISMISS + key),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, SERVICE_CHANNEL)
        else Notification.Builder(this)
        builder.setSmallIcon(R.drawable.ic_reminder)
            .setContentTitle(title)
            .setContentText(if (isPomodoro) "Time is up · Tap Stop to silence" else "Habit alarm ringing")
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setWhen(time).setShowWhen(true)
            .setOngoing(true)
            .setContentIntent(open)
            .setDeleteIntent(dismiss)
        if (isPomodoro) {
            builder.addAction(Notification.Action.Builder(null, "Stop", dismiss).build())
        } else {
            val complete = PendingIntent.getBroadcast(
                this, ("complete:$key").hashCode(),
                Intent(this, ReminderReceiver::class.java).setAction("kaizen.COMPLETE.$key"),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
            builder.addAction(Notification.Action.Builder(null, "Complete", complete).build())
            builder.addAction(Notification.Action.Builder(null, "Dismiss", dismiss).build())
        }
        return builder.build()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val key = intent?.getStringExtra(EXTRA_KEY)
        val isPomodoro = intent?.getBooleanExtra(EXTRA_IS_POMODORO, false) == true
        val title = intent?.getStringExtra(EXTRA_TITLE)
            ?: if (isPomodoro) "Pomodoro complete" else "Habit alarm"
        val time = intent?.getLongExtra(EXTRA_TIME, System.currentTimeMillis())
            ?: System.currentTimeMillis()
        if (key == null) {
            stopSelf()
            return START_NOT_STICKY
        }

        ensureServiceChannel()
        val notification = buildNotification(key, title, time, isPomodoro)
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }

        stopPlayback()
        activeKey = key
        acquireWakeLock()
        requestFocus()
        startAudio()
        startVibration()
        handler.removeCallbacks(autoStop)
        handler.postDelayed(autoStop, AUTO_STOP_MS)
        return START_NOT_STICKY
    }

    private fun acquireWakeLock() {
        val power = getSystemService(PowerManager::class.java)
        wakeLock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Kaizen:HabitAlarm").apply {
            acquire(AUTO_STOP_MS + 10_000L)
        }
    }

    @Suppress("DEPRECATION")
    private fun requestFocus() {
        val manager = getSystemService(AudioManager::class.java) ?: return
        audioManager = manager
        if (Build.VERSION.SDK_INT >= 26) {
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE)
                .setAudioAttributes(attrs)
                .build()
            focusRequest = req
            manager.requestAudioFocus(req)
        } else {
            manager.requestAudioFocus(
                null,
                AudioManager.STREAM_ALARM,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_EXCLUSIVE
            )
        }
    }

    private fun startAudio() {
        val uris = listOfNotNull(
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        )
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        for (uri in uris) {
            try {
                val mp = MediaPlayer().apply {
                    setAudioAttributes(attrs)
                    setDataSource(applicationContext, uri)
                    isLooping = true
                    setOnErrorListener { _, _, _ ->
                        stopSelf()
                        true
                    }
                    prepare()
                    start()
                }
                player = mp
                return
            } catch (e: Exception) {
                Log.w("KaizenAlarm", "Failed to play alarm URI $uri", e)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun startVibration() {
        val vib = if (Build.VERSION.SDK_INT >= 31) {
            getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            getSystemService(Vibrator::class.java)
        } ?: return
        if (!vib.hasVibrator()) return
        vibrator = vib
        val pattern = longArrayOf(0, 600, 400, 600)
        if (Build.VERSION.SDK_INT >= 26) {
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .build()
            vib.vibrate(VibrationEffect.createWaveform(pattern, 0), attrs)
        } else {
            vib.vibrate(pattern, 0)
        }
    }

    @Suppress("DEPRECATION")
    private fun stopPlayback() {
        handler.removeCallbacks(autoStop)
        player?.let { mp ->
            try {
                if (mp.isPlaying) mp.stop()
            } catch (_: Exception) {}
            try {
                mp.release()
            } catch (_: Exception) {}
        }
        player = null

        vibrator?.let {
            try {
                it.cancel()
            } catch (_: Exception) {}
        }
        vibrator = null

        audioManager?.let { manager ->
            if (Build.VERSION.SDK_INT >= 26) {
                focusRequest?.let { manager.abandonAudioFocusRequest(it) }
            } else {
                manager.abandonAudioFocus(null)
            }
        }
        focusRequest = null

        wakeLock?.let {
            if (it.isHeld) {
                try {
                    it.release()
                } catch (_: Exception) {}
            }
        }
        wakeLock = null
    }

    override fun onDestroy() {
        activeKey = null
        stopPlayback()
        if (Build.VERSION.SDK_INT >= 24) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        }
        super.onDestroy()
    }
}
