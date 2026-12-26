package com.simplelive.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.hardware.display.DisplayManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.DisplayMetrics
import android.view.Display
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var appWindowChannel: MethodChannel? = null
    private var backgroundPlaybackChannel: MethodChannel? = null
    private var lastWindowState: Map<String, Any>? = null
    private var backgroundReceiverRegistered = false

    private val backgroundControlReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val control = intent?.getStringExtra(BackgroundPlaybackService.EXTRA_CONTROL)
                ?: return
            backgroundPlaybackChannel?.invokeMethod(control, null)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        appWindowChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            APP_WINDOW_CHANNEL,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getWindowState" -> result.success(buildWindowState())
                    "getFoldableShortSide" -> result.success(
                        foldableShortSide(call.argument<Boolean>("hasFold") == true)
                    )
                    "exitPip" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            isInPictureInPictureMode) {
                            startActivity(Intent(this, MainActivity::class.java).apply {
                                addFlags(Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
                            })
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        emitWindowState(force = true)
        foldableShortSide()
        backgroundPlaybackChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "simple_live/background_playback",
        )
        backgroundPlaybackChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    startService()
                    result.success(null)
                }

                "stop" -> {
                    stopService(Intent(this, BackgroundPlaybackService::class.java))
                    result.success(null)
                }

                "updateMetadata" -> {
                    startBackgroundServiceCommand(
                        BackgroundPlaybackService.ACTION_UPDATE_METADATA,
                    ) { intent ->
                        intent.putExtra(
                            BackgroundPlaybackService.EXTRA_TITLE,
                            call.argument<String>("title"),
                        )
                        intent.putExtra(
                            BackgroundPlaybackService.EXTRA_ARTIST,
                            call.argument<String>("artist"),
                        )
                        intent.putExtra(
                            BackgroundPlaybackService.EXTRA_ALBUM,
                            call.argument<String>("album"),
                        )
                    }
                    result.success(null)
                }

                "setPlaybackState" -> {
                    startBackgroundServiceCommand(
                        BackgroundPlaybackService.ACTION_UPDATE_PLAYBACK_STATE,
                    ) { intent ->
                        intent.putExtra(
                            BackgroundPlaybackService.EXTRA_PLAYING,
                            call.argument<Boolean>("playing") ?: false,
                        )
                    }
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "simple_live/background_playback_guide",
        ).setMethodCallHandler { call, result ->
            val opened = when (call.method) {
                "openBatteryOptimization" -> openBatteryOptimizationSettings()
                "openAppBatteryManagement" -> openAppDetailsSettings()
                "openAutostart" -> openAutostartSettings()
                "openNotifications" -> openNotificationSettings()
                else -> null
            }
            if (opened == null) {
                result.notImplemented()
            } else {
                result.success(opened)
            }
        }
        registerBackgroundControlReceiver()
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "simple_live/live_notifications",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "showLiveStart" -> {
                    showLiveStartNotification(
                        notificationId = call.argument<Int>("notificationId") ?: 1002,
                        title = call.argument<String>("title") ?: "特别关注开播了",
                        body = call.argument<String>("body") ?: "点击回到 Simple Live",
                    )
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "simple_live/app_icon",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "setIcon" -> {
                    val icon = call.argument<String>("icon") ?: "classic"
                    try {
                        setLauncherIcon(icon)
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("APP_ICON_SWITCH_FAILED", error.message, null)
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun onResume() {
        super.onResume()
        emitWindowState()
    }

    override fun onDestroy() {
        if (backgroundReceiverRegistered) {
            unregisterReceiver(backgroundControlReceiver)
            backgroundReceiverRegistered = false
        }
        super.onDestroy()
    }

    private fun registerBackgroundControlReceiver() {
        if (backgroundReceiverRegistered) return
        val filter = IntentFilter(BackgroundPlaybackService.ACTION_CONTROL)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(backgroundControlReceiver, filter, RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(backgroundControlReceiver, filter)
        }
        backgroundReceiverRegistered = true
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        foldableShortSide()
        emitWindowState()
    }

    // Remember the inner panel even if settings are opened only after folding.
    // Never count monitors, a virtual display or the current split-screen window.
    @Suppress("DEPRECATION")
    private fun foldableShortSide(hasFold: Boolean = false): Double? = runCatching {
        val manager = getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
        // DISPLAY_CATEGORY_BUILT_IN_DISPLAYS is named in SDK 36.1.
        val panels = if (Build.VERSION.SDK_INT >= 36) {
            manager.getDisplays("android.hardware.display.category.BUILT_IN_DISPLAYS")
        } else emptyArray<Display>()
        val prefs = getPreferences(Context.MODE_PRIVATE)
        val key = "foldableShortSide.${Build.DEVICE}"
        val hasHinge = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_SENSOR_HINGE_ANGLE)
        if (panels.size < 2 && !hasFold && !hasHinge && !prefs.contains(key)) {
            return@runCatching null
        }
        val displays = if (panels.size >= 2) panels.toList()
            else listOfNotNull(manager.getDisplay(Display.DEFAULT_DISPLAY))
        val measured = displays.mapNotNull { panel ->
            val metrics = DisplayMetrics()
            panel.getRealMetrics(metrics)
            if (metrics.density <= 0f) null
            else minOf(metrics.widthPixels, metrics.heightPixels) / metrics.density
        }.maxOrNull() ?: 0f
        val previous = prefs.getFloat(key, 0f)
        val largest = maxOf(previous, measured)
        if (largest != previous) prefs.edit().putFloat(key, largest).apply()
        largest.toDouble()
    }.getOrNull()

    override fun onMultiWindowModeChanged(isInMultiWindowMode: Boolean) {
        super.onMultiWindowModeChanged(isInMultiWindowMode)
        emitWindowState()
    }

    override fun onMultiWindowModeChanged(
        isInMultiWindowMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onMultiWindowModeChanged(isInMultiWindowMode, newConfig)
        emitWindowState()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode)
        emitWindowState()
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        emitWindowState()
    }

    private fun emitWindowState(force: Boolean = false) {
        val channel = appWindowChannel ?: return
        val state = buildWindowState()
        if (!force && state == lastWindowState) {
            return
        }
        lastWindowState = state
        runOnUiThread {
            channel.invokeMethod("windowStateChanged", state)
        }
    }

    private fun buildWindowState(): Map<String, Any> {
        val inPip = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            isInPictureInPictureMode
        val inMultiWindow = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
            isInMultiWindowMode
        return mapOf(
            "inPip" to inPip,
            "inMultiWindow" to inMultiWindow,
            "isFreeform" to isFreeformWindow(inPip),
        )
    }

    private fun isFreeformWindow(inPip: Boolean): Boolean {
        if (inPip) {
            return false
        }

        val reflectedMode = try {
            val windowConfiguration = resources.configuration.javaClass
                .getMethod("getWindowConfiguration")
                .invoke(resources.configuration)
            windowConfiguration?.javaClass
                ?.getMethod("getWindowingMode")
                ?.invoke(windowConfiguration) as? Int
        } catch (_: Throwable) {
            null
        }
        if (reflectedMode == WINDOWING_MODE_FREEFORM) {
            return true
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val current = windowManager.currentWindowMetrics.bounds
            val maximum = windowManager.maximumWindowMetrics.bounds
            val constrainedOnBothAxes =
                current.width() * 100 < maximum.width() * 95 &&
                    current.height() * 100 < maximum.height() * 95
            return constrainedOnBothAxes
        }
        return false
    }

    private fun startService() {
        val intent = Intent(this, BackgroundPlaybackService::class.java)
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    private fun startBackgroundServiceCommand(
        action: String,
        configure: (Intent) -> Unit,
    ) {
        val intent = Intent(this, BackgroundPlaybackService::class.java).setAction(action)
        configure(intent)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    private fun openBatteryOptimizationSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return openAppDetailsSettings()
        }
        return openSettingsIntent(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
    }

    private fun openAppDetailsSettings(): Boolean {
        return openSettingsIntent(
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:$packageName")
            },
        )
    }

    private fun openNotificationSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return openAppDetailsSettings()
        }
        return openSettingsIntent(
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            },
        )
    }

    private fun openAutostartSettings(): Boolean {
        val vendorIntents = listOf(
            Intent("miui.intent.action.OP_AUTO_START").setPackage("com.miui.securitycenter"),
            Intent("com.coloros.safecenter.action.STARTUP_SETTING")
                .setPackage("com.coloros.safecenter"),
            Intent("com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity")
                .setPackage("com.iqoo.secure"),
            Intent("huawei.intent.action.HSM_BOOTAPP_MANAGER")
                .setPackage("com.huawei.systemmanager"),
            Intent("com.meizu.safe.security.SHOW_APPSEC").setPackage("com.meizu.safe"),
        )
        for (intent in vendorIntents) {
            if (openSettingsIntent(intent)) {
                return true
            }
        }
        return openAppDetailsSettings()
    }

    private fun openSettingsIntent(intent: Intent): Boolean {
        return try {
            if (intent.resolveActivity(packageManager) == null) {
                false
            } else {
                startActivity(intent)
                true
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun setLauncherIcon(icon: String) {
        val classic = ComponentName(this, "$packageName.ClassicIcon")
        val simpleLive = ComponentName(this, "$packageName.SimpleLiveIcon")
        val useModern = icon == "modern" || icon == "simplelive"
        val selected = if (useModern) simpleLive else classic
        val unselected = if (useModern) classic else simpleLive

        packageManager.setComponentEnabledSetting(
            selected,
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
            PackageManager.DONT_KILL_APP,
        )
        packageManager.setComponentEnabledSetting(
            unselected,
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
            PackageManager.DONT_KILL_APP,
        )
    }

    private fun showLiveStartNotification(notificationId: Int, title: String, body: String) {
        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        createLiveStartNotificationChannel(manager)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, LIVE_START_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notification = builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setShowWhen(true)
            .setContentIntent(
                PendingIntent.getActivity(
                    this,
                    notificationId,
                    Intent(this, MainActivity::class.java).apply {
                        flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
                    },
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
            .build()
        manager.notify(notificationId, notification)
    }

    private fun createLiveStartNotificationChannel(manager: NotificationManager) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val channel = NotificationChannel(
            LIVE_START_CHANNEL_ID,
            "开播提醒",
            NotificationManager.IMPORTANCE_DEFAULT,
        )
        channel.description = "特别关注主播开播提醒"
        manager.createNotificationChannel(channel)
    }

    companion object {
        private const val APP_WINDOW_CHANNEL = "simple_live/app_window"
        private const val LIVE_START_CHANNEL_ID = "simple_live_live_start"
        private const val WINDOWING_MODE_FREEFORM = 5
    }
}
