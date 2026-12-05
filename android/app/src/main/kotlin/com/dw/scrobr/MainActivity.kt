package com.dw.scrobr

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.documentfile.provider.DocumentFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

class MainActivity : FlutterActivity() {
    private val channelName = "com.dw.scrobr/backup"
    private val notificationsChannel = "com.dw.scrobr/notifications"
    private val secureChannel = "com.dw.scrobr/secure"
    private val deepLinkChannelName = "com.dw.scrobr/deeplinks"
    private val pickRequest = 4711
    private val notificationPermissionRequest = 4712
    private var pendingPick: MethodChannel.Result? = null
    private var deepLinkChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        deepLinkChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, deepLinkChannelName)
                .also { channel ->
                    channel.setMethodCallHandler { call, result ->
                        if (call.method == "getInitialLink") {
                            result.success(intent?.data?.toString())
                        } else {
                            result.notImplemented()
                        }
                    }
                }
        CalendarNotifier.createChannel(this)
        CalendarNotificationScheduler.ensureScheduled(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, secureChannel)
            .setMethodCallHandler { call, result ->
                val key = call.argument<String>("key")
                try {
                    when (call.method) {
                        "get" -> result.success(
                            key?.let { SecurePrefs.get(this, it) },
                        )
                        "set" -> {
                            val value = call.argument<String>("value")
                            if (key == null || value == null) {
                                result.error("bad_args", "key and value are required", null)
                            } else {
                                SecurePrefs.set(this, key, value)
                                result.success(null)
                            }
                        }
                        "remove" -> {
                            if (key == null) {
                                result.error("bad_args", "key is required", null)
                            } else {
                                SecurePrefs.remove(this, key)
                                result.success(null)
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (error: Exception) {
                    result.error(
                        "secure_store",
                        error.message ?: error.javaClass.simpleName,
                        null,
                    )
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, notificationsChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setLanguage" -> {
                        val language = call.argument<String>("language") ?: "system"
                        if (language in listOf("system", "en", "fr")) {
                            getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE).edit()
                                .putString("flutter.scrobr_language", language).apply()
                            CalendarNotifier.createChannel(this)
                            CalendarWidgetProvider.updateAll(this)
                        }
                        result.success(null)
                    }
                    "setEnabled" -> {
                        val enabled = call.argument<Boolean>("enabled") == true
                        if (enabled) {
                            requestNotificationPermission()
                            if (!CalendarNotificationScheduler.canScheduleExact(this)) {
                                requestExactAlarmPermission()
                            }
                        }
                        CalendarNotificationScheduler.setEnabled(this, enabled)
                        result.success(CalendarNotifier.hasPermission(this))
                    }
                    "permission" -> result.success(CalendarNotifier.hasPermission(this))
                    "notificationsEnabled" -> result.success(
                        NotificationManagerCompat.from(this).areNotificationsEnabled(),
                    )
                    "exactAlarmPermission" ->
                        result.success(CalendarNotificationScheduler.canScheduleExact(this))
                    "requestExactAlarmPermission" -> {
                        requestExactAlarmPermission()
                        result.success(null)
                    }
                    "openNotificationSettings" -> {
                        CalendarNotifier.openNotificationSettings(this)
                        result.success(null)
                    }
                    "status" -> result.success(CalendarNotificationStatus.snapshot(this))
                    "scheduled" -> result.success(CalendarNotificationStatus.scheduled(this))
                    "syncEntries" -> syncEntries(call, result)
                    "testNow" -> testNow(call, result)
                    "scheduleTest" -> scheduleTest(call, result)
                    "cancelTests" -> {
                        CalendarNotificationScheduler.cancelTests(this)
                        result.success(null)
                    }
                    "runSyncNow" -> {
                        CalendarNotificationScheduler.runNow(this)
                        result.success(CalendarNotificationStore.enabled(this))
                    }
                    "reschedule" ->
                        result.success(CalendarNotificationScheduler.rescheduleAll(this))
                    "logs" -> result.success(NotificationLog.read(this))
                    "clearLogs" -> {
                        NotificationLog.clear(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickDirectory" -> pickDirectory(result)
                    "directoryName" -> {
                        val uri = call.argument<String>("uri")
                        val name = uri?.let {
                            DocumentFile.fromTreeUri(this, Uri.parse(it))?.name
                        }
                        result.success(name)
                    }
                    "schedule" -> {
                        BackupScheduler.scheduleNext(this, append = false)
                        result.success(null)
                    }
                    "backupNow" -> {
                        BackupScheduler.runNow(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onResume() {
        super.onResume()
        // The user may have just granted notifications or exact alarms in
        // system settings; rebuild the chain with the new capability.
        CalendarNotificationScheduler.ensureScheduled(this)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        deepLinkChannel?.invokeMethod("link", intent.data?.toString())
    }

    private fun syncEntries(call: MethodCall, result: MethodChannel.Result) {
        val raw = call.argument<List<*>>("entries") ?: emptyList<Any?>()
        val entries = raw.mapNotNull { value ->
            (value as? Map<*, *>)?.let { CalendarNotificationEntry.fromDart(it) }
        }
        val replace = call.argument<Boolean>("replace") ?: true
        if (replace) {
            CalendarNotificationStore.upsert(
                this,
                entries,
                CalendarNotificationStore.ORIGIN_APP,
            )
        } else {
            CalendarNotificationStore.putAll(
                this,
                entries,
                CalendarNotificationStore.ORIGIN_APP,
            )
        }
        val scheduled = CalendarNotificationScheduler.rescheduleAll(this)
        val exact = entries.count { it.exactAt != null }
        result.success(
            mapOf(
                "scheduled" to scheduled,
                "total" to entries.size,
                "exact" to exact,
                "fallback" to (entries.size - exact),
            ),
        )
    }

    private fun testNow(call: MethodCall, result: MethodChannel.Result) {
        val entry = testEntry(
            mediaType = call.argument<String>("media_type") ?: "episode",
            title = call.argument<String>("title") ?: "Test release",
            subtitle = call.argument<String>("subtitle") ?: "Test notification",
            at = System.currentTimeMillis(),
        )
        result.success(CalendarNotifier.post(this, entry, test = true))
    }

    private fun scheduleTest(call: MethodCall, result: MethodChannel.Result) {
        val at = CalendarNotificationScheduler.scheduleTest(
            context = this,
            mediaType = call.argument<String>("media_type") ?: "episode",
            title = call.argument<String>("title") ?: "Test release",
            subtitle = call.argument<String>("subtitle") ?: "Test notification",
            delaySeconds = call.argument<Int>("delay_seconds") ?: 10,
        )
        result.success(at)
    }

    private fun testEntry(
        mediaType: String,
        title: String,
        subtitle: String,
        at: Long,
    ): CalendarNotificationEntry {
        val movie = mediaType == "movie"
        return CalendarNotificationEntry(
            key = "test:${UUID.randomUUID()}",
            mediaType = if (movie) "movie" else "episode",
            title = title,
            subtitle = subtitle,
            releaseDate = CalendarTime.dateString(at),
            exactAt = at,
            exactSource = "test",
            origin = CalendarNotificationStore.ORIGIN_TEST,
            updatedAt = System.currentTimeMillis(),
        )
    }

    private fun requestExactAlarmPermission() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        try {
            startActivity(
                Intent(
                    Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                    Uri.parse("package:$packageName"),
                ),
            )
        } catch (_: Exception) {
            startActivity(
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.parse("package:$packageName"),
                ),
            )
        }
    }

    private fun requestNotificationPermission() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            !CalendarNotifier.hasPermission(this)
        ) {
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                notificationPermissionRequest,
            )
        }
    }

    private fun pickDirectory(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("busy", "Folder picker is already open", null)
            return
        }
        pendingPick = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                    Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
            )
        }
        startActivityForResult(intent, pickRequest)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != pickRequest) return
        val result = pendingPick
        pendingPick = null
        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            result?.success(null)
            return
        }
        val uri = data.data!!
        try {
            contentResolver.takePersistableUriPermission(
                uri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or
                    Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
            )
            result?.success(uri.toString())
        } catch (e: SecurityException) {
            result?.error("permission", "Folder does not support persistent access", null)
        }
    }
}
