package com.example.kaizen

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        val rawAction = intent.action
        if (rawAction != null && rawAction.startsWith(ReminderScheduler.ACTION_DISMISS)) {
            ReminderScheduler(app).dismiss(rawAction.removePrefix(ReminderScheduler.ACTION_DISMISS))
            return
        }
        val pending = goAsync()
        val action = rawAction?.takeIf { it.startsWith("kaizen.COMPLETE.") }
            ?.removePrefix("kaizen.COMPLETE.")
        if (action != null) {
            HabitAlarmService.stop(app, onlyKey = action)
        }
        val wake = app.getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Kaizen:Reminder")
        wake.acquire(10000)
        val main = Handler(Looper.getMainLooper())
        var engine: FlutterEngine? = null
        var finished = false
        fun finish() {
            if (finished) return
            finished = true
            engine?.destroy()
            if (wake.isHeld) wake.release()
            pending.finish()
        }
        main.postDelayed({ finish() }, 9000)

        // A cold process runs only the database planner, without an Activity.
        fun background() {
            if (finished || engine != null) return
            try {
                val worker = FlutterEngine(app)
                engine = worker
                val channel = MethodChannel(worker.dartExecutor.binaryMessenger, ReminderScheduler.BRIDGE)
                channel.setMethodCallHandler { call, result ->
                    when (call.method) {
                        "action" -> result.success(action)
                        "apply" -> {
                            ReminderScheduler(app).apply(call.arguments as Map<*, *>)
                            result.success(null)
                        }
                        "finished" -> {
                            result.success(null)
                            main.post { finish() }
                        }
                        else -> result.notImplemented()
                    }
                }
                val path = FlutterInjector.instance().flutterLoader().findAppBundlePath()
                worker.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(path, "reminderMain"))
            } catch (e: Exception) {
                Log.e("KaizenReminder", "Could not restore reminders", e)
                finish()
            }
        }
        val channel = ReminderScheduler.foreground
        if (channel == null) {
            background()
        } else {
            channel.invokeMethod("refresh", action, object : MethodChannel.Result {
                override fun success(result: Any?) = finish()
                override fun error(code: String, message: String?, details: Any?) = background()
                override fun notImplemented() = background()
            })
        }
    }
}
