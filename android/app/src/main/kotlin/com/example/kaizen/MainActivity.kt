package com.example.kaizen

import android.app.Activity
import android.app.admin.DevicePolicyManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQUEST_SAVE_BACKUP = 710
        private const val REQUEST_OPEN_BACKUP = 711
        private const val MAX_BACKUP_BYTES = 20 * 1024 * 1024
    }

    private var pendingBackupResult: MethodChannel.Result? = null
    private var pendingBackupContent: String? = null

    override fun getInitialRoute(): String? =
        destination(intent?.action) ?: super.getInitialRoute()

    private fun destination(action: String?) = when (action) {
        SleepTimer.OPEN -> "/timer"
        ReminderScheduler.OPEN_TASKS -> "/tasks"
        ReminderScheduler.OPEN_HABITS -> "/habits"
        else -> null
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        destination(intent.action)?.let { flutterEngine?.navigationChannel?.pushRoute(it) }
    }

    private fun setup(action: String, timer: SleepTimer) {
        val app = Uri.parse("package:$packageName")
        when (action) {
            "secure" -> startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS))
            "exact" -> if (Build.VERSION.SDK_INT >= 31) {
                startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, app))
            }
            "admin" -> startActivity(Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN)
                .putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, timer.admin)
                .putExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION,
                    "Kaizen uses only the force-lock policy when your sleep timer ends."))
            "notifications" -> {
                val prefs = getSharedPreferences("sleep_alarm", MODE_PRIVATE)
                if (Build.VERSION.SDK_INT >= 33 && (!prefs.getBoolean("asked", false) ||
                    shouldShowRequestPermissionRationale(android.Manifest.permission.POST_NOTIFICATIONS))) {
                    prefs.edit().putBoolean("asked", true).apply()
                    requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 602)
                } else if (Build.VERSION.SDK_INT >= 26) {
                    startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
                } else startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app))
            }
            "remove" -> {
                timer.disable()
                (getSystemService(DEVICE_POLICY_SERVICE) as DevicePolicyManager).removeActiveAdmin(timer.admin)
            }
            else -> error("Unknown permission")
        }
    }

    private var reminders: MethodChannel? = null

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (ReminderScheduler.foreground === reminders) ReminderScheduler.foreground = null
        reminders?.setMethodCallHandler(null)
        pendingBackupResult?.success(null)
        pendingBackupResult = null
        pendingBackupContent = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQUEST_SAVE_BACKUP || requestCode == REQUEST_OPEN_BACKUP) {
            val result = pendingBackupResult
            val content = pendingBackupContent
            pendingBackupResult = null
            pendingBackupContent = null
            if (result == null) return
            val uri = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                result.success(if (requestCode == REQUEST_SAVE_BACKUP) false else null)
                return
            }
            if (requestCode == REQUEST_SAVE_BACKUP) {
                Thread {
                    try {
                        val text = content ?: error("Missing backup content")
                        val stream = contentResolver.openOutputStream(uri, "wt")
                            ?: error("Could not open file for writing")
                        stream.use { it.write(text.toByteArray(Charsets.UTF_8)) }
                        runOnUiThread { result.success(true) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("BACKUP_SAVE", e.message, null) }
                    }
                }.start()
            } else {
                Thread {
                    try {
                        val stream = contentResolver.openInputStream(uri)
                            ?: error("Could not open backup file")
                        val bytes = stream.use { input ->
                            val out = java.io.ByteArrayOutputStream()
                            val buffer = ByteArray(8192)
                            var total = 0
                            while (true) {
                                val read = input.read(buffer)
                                if (read < 0) break
                                total += read
                                if (total > MAX_BACKUP_BYTES) error("Backup file is too large")
                                out.write(buffer, 0, read)
                            }
                            out.toByteArray()
                        }
                        val text = bytes.toString(Charsets.UTF_8)
                        runOnUiThread { result.success(text) }
                    } catch (e: Exception) {
                        runOnUiThread { result.error("BACKUP_OPEN", e.message, null) }
                    }
                }.start()
            }
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    @Suppress("DEPRECATION")
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val timer = SleepTimer(this)
        val scheduler = ReminderScheduler(this)
        reminders = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, ReminderScheduler.BRIDGE)
        reminders?.setMethodCallHandler { call, result ->
            try {
                if (call.method == "apply") {
                    scheduler.apply(call.arguments as Map<*, *>)
                    ReminderScheduler.foreground = reminders
                    result.success(null)
                } else {
                    when (call.method) {
                        "exact", "notifications" -> setup(call.method, timer)
                        "status" -> Unit
                        else -> return@setMethodCallHandler result.notImplemented()
                    }
                    result.success(scheduler.status())
                }
            } catch (e: Exception) {
                result.error("REMINDERS", e.message, null)
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kaizen/sleep")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "status" -> Unit
                        "setup" -> setup(call.arguments as String, timer)
                        "enable" -> timer.enable(call.arguments as Boolean)
                        "schedule" -> timer.schedule(
                            (call.argument<Number>("end") ?: error("Missing deadline")).toLong(),
                            call.argument<Boolean>("lock") == true,
                            call.argument<String>("mode") ?: SleepTimer.MODE_SLEEP)
                        "cancel" -> timer.cancel()
                        else -> return@setMethodCallHandler result.notImplemented()
                    }
                    result.success(timer.status())
                } catch (e: Exception) {
                    result.error("SLEEP_TIMER", e.message, null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kaizen/notes")
            .setMethodCallHandler { call, result ->
                if (call.method != "share") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val send = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                }
                startActivity(Intent.createChooser(send, "Share note"))
                result.success(null)
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kaizen/backup")
            .setMethodCallHandler { call, result ->
                if (pendingBackupResult != null) {
                    result.error("BUSY", "Another file dialog is already open", null)
                    return@setMethodCallHandler
                }
                try {
                    when (call.method) {
                        "save" -> {
                            val filename = call.argument<String>("filename") ?: "kaizen-backup.json"
                            val content = call.argument<String>("content") ?: error("Missing backup content")
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "application/json"
                                putExtra(Intent.EXTRA_TITLE, filename)
                            }
                            pendingBackupResult = result
                            pendingBackupContent = content
                            startActivityForResult(intent, REQUEST_SAVE_BACKUP)
                        }
                        "open" -> {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = "*/*"
                                putExtra(
                                    Intent.EXTRA_MIME_TYPES,
                                    arrayOf("application/json", "text/plain", "application/octet-stream")
                                )
                            }
                            pendingBackupResult = result
                            startActivityForResult(intent, REQUEST_OPEN_BACKUP)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    pendingBackupResult = null
                    pendingBackupContent = null
                    result.error("BACKUP", e.message, null)
                }
            }
    }
}



