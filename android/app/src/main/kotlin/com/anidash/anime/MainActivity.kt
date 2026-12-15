package com.anidash.anime

import android.content.Context
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.hardware.display.DisplayManager
import android.view.Display
import android.view.KeyEvent
import android.view.OrientationEventListener
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors
import androidx.core.content.FileProvider
import android.content.ComponentName
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.app.ActivityManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.IntentFilter
import android.graphics.drawable.Icon
import android.util.Rational

class MainActivity : FlutterFragmentActivity() {
    private var landscapeListener: OrientationEventListener? = null
    private var volumeChannel: MethodChannel? = null
    private var interceptVolumeKeys = false
    private var shouldInterceptVolumeKeys = false
    private var isScreenshotPrivacyEnabled = false
    private var isRecentAppsPrivacyEnabled = true
    private var isInForeground = true
    private var displayListener: DisplayManager.DisplayListener? = null
    private var audioFocusChannel: MethodChannel? = null
    private var pipChannel: MethodChannel? = null
    private var audioManager: AudioManager? = null
    private var audioFocusRequest: AudioFocusRequest? = null
    private var hasAudioFocus = false
    private val callStateHandler = Handler(Looper.getMainLooper())
    private var callStateMonitorRunning = false
    private var wasCallAudioActive = false
    private val muxExecutor = Executors.newSingleThreadExecutor()
    private val updateTaskPrefs by lazy {
        getSharedPreferences("anidash_updater", Context.MODE_PRIVATE)
    }

    private fun removeOldUpdateTasks() {
        if (!updateTaskPrefs.getBoolean("deduplicate_after_install", false)) return
        updateTaskPrefs.edit().remove("deduplicate_after_install").apply()
        try {
            val manager = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
            manager?.appTasks?.forEach { appTask ->
                val info = appTask.taskInfo
                if (info.taskId != taskId &&
                    info.baseActivity?.packageName == packageName) {
                    appTask.finishAndRemoveTask()
                }
            }
        } catch (_: Exception) {
            // OEMs can restrict task enumeration; do not interrupt startup.
        }
    }
    private var pipIsPlaying = true

    companion object {
        private const val ACTION_PIP_CONTROL = "com.anidash.anime.PIP_CONTROL"
        private const val EXTRA_CONTROL_TYPE = "control_type"
    }

    private val pipReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent == null || intent.action != ACTION_PIP_CONTROL) return
            val control = intent.getStringExtra(EXTRA_CONTROL_TYPE) ?: return
            runOnUiThread {
                pipChannel?.invokeMethod("onPiPAction", control)
            }
        }
    }

    private val audioFocusChangeListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        runOnUiThread {
            when (focusChange) {
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                    audioFocusChannel?.invokeMethod("onAudioFocusLossTransient", null)
                }
                AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                    // Ordinary notifications may duck without pausing. Some
                    // OEM dialers and VoIP apps also report an active call as
                    // CAN_DUCK, so pause only when Android is in a call mode.
                    if (isCallAudioActive()) {
                        audioFocusChannel?.invokeMethod("onAudioFocusLossTransient", null)
                    }
                }
                AudioManager.AUDIOFOCUS_LOSS -> {
                    hasAudioFocus = false
                    audioFocusChannel?.invokeMethod("onAudioFocusLoss", null)
                }
                AudioManager.AUDIOFOCUS_GAIN -> {
                    hasAudioFocus = true
                    audioFocusChannel?.invokeMethod("onAudioFocusGain", null)
                }
            }
        }
    }

    private fun isCallAudioActive(): Boolean {
        val mode = (audioManager ?: getSystemService(Context.AUDIO_SERVICE) as? AudioManager)?.mode
            ?: return false
        return mode == AudioManager.MODE_RINGTONE ||
            mode == AudioManager.MODE_IN_CALL ||
            mode == AudioManager.MODE_IN_COMMUNICATION ||
            (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                mode == AudioManager.MODE_CALL_SCREENING)
    }

    private val callStateMonitor = object : Runnable {
        override fun run() {
            if (!callStateMonitorRunning) return
            val callActive = isCallAudioActive()
            if (callActive != wasCallAudioActive) {
                wasCallAudioActive = callActive
                audioFocusChannel?.invokeMethod(
                    if (callActive) "onAudioFocusLossTransient" else "onAudioFocusGain",
                    null
                )
            }
            callStateHandler.postDelayed(this, 250L)
        }
    }

    private fun startCallStateMonitor() {
        if (callStateMonitorRunning) return
        callStateMonitorRunning = true
        // Start from a neutral state so an already-active call is reported on
        // the first poll instead of being silently treated as the baseline.
        wasCallAudioActive = false
        callStateHandler.post(callStateMonitor)
    }

    private fun stopCallStateMonitor() {
        callStateMonitorRunning = false
        callStateHandler.removeCallbacks(callStateMonitor)
        wasCallAudioActive = false
    }

    private fun requestAudioFocus(): Boolean {
        val am = audioManager ?: (getSystemService(Context.AUDIO_SERVICE) as? AudioManager).also { audioManager = it }
        if (am == null) return false

        // Playback can request focus once when MPV starts and once more after
        // its audio output is attached. Re-requesting by abandoning the active
        // request first emits a focus-loss callback on some Android devices,
        // making AniDash pause its own video after the first second or two.
        // An already-held focus grant is valid and must be reused.
        startCallStateMonitor()
        if (hasAudioFocus) return true

        val result = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val playbackAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                .build()
            val request = audioFocusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(playbackAttributes)
                .setOnAudioFocusChangeListener(audioFocusChangeListener)
                .setWillPauseWhenDucked(false)
                .build()
            audioFocusRequest = request
            am.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            am.requestAudioFocus(
                audioFocusChangeListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN
            )
        }

        hasAudioFocus = (result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
        return hasAudioFocus
    }

    private fun abandonAudioFocus() {
        stopCallStateMonitor()
        val am = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            audioFocusRequest?.let { am.abandonAudioFocusRequest(it) }
            audioFocusRequest = null
        } else {
            @Suppress("DEPRECATION")
            am.abandonAudioFocus(audioFocusChangeListener)
        }
        hasAudioFocus = false
    }

    private fun updateSecureFlag() {
        val displayManager = getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager
        val isCasting = displayManager?.displays?.any { it.displayId != Display.DEFAULT_DISPLAY } == true

        runOnUiThread {
            val inPip = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && isInPictureInPictureMode
            val hideFromRecents = isRecentAppsPrivacyEnabled && !isInForeground && !inPip
            if ((isScreenshotPrivacyEnabled || hideFromRecents) && !isCasting) {
                window.setFlags(
                    android.view.WindowManager.LayoutParams.FLAG_SECURE,
                    android.view.WindowManager.LayoutParams.FLAG_SECURE
                )
            } else {
                window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
    }

    private var lastOrientationChangeTime: Long = 0L
    private var pendingLandscape: Int? = null
    private var pendingLandscapeSince: Long = 0L

    private fun hideSystemBars() {
        runOnUiThread {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    val controller = window.insetsController
                    controller?.hide(android.view.WindowInsets.Type.statusBars() or android.view.WindowInsets.Type.navigationBars())
                    controller?.systemBarsBehavior =
                        android.view.WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
                } else {
                    @Suppress("DEPRECATION")
                    window.decorView.systemUiVisibility = (
                        android.view.View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
                        or android.view.View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                        or android.view.View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                        or android.view.View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                        or android.view.View.SYSTEM_UI_FLAG_HIDE_NAVIGATION
                        or android.view.View.SYSTEM_UI_FLAG_FULLSCREEN
                    )
                }
            } catch (_: Exception) {}
        }
    }

    private fun showSystemBars() {
        runOnUiThread {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    val controller = window.insetsController
                    controller?.show(android.view.WindowInsets.Type.statusBars() or android.view.WindowInsets.Type.navigationBars())
                } else {
                    @Suppress("DEPRECATION")
                    window.decorView.systemUiVisibility = (
                        android.view.View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                        or android.view.View.SYSTEM_UI_FLAG_VISIBLE
                    )
                }
            } catch (_: Exception) {}
        }
    }

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        if (newConfig.orientation == android.content.res.Configuration.ORIENTATION_LANDSCAPE) {
            hideSystemBars()
        }
    }

    private fun enableLandscapeRotation() {
        landscapeListener?.disable()
        landscapeListener = object : OrientationEventListener(this) {
            override fun onOrientationChanged(orientation: Int) {
                if (orientation == ORIENTATION_UNKNOWN) return
                val now = System.currentTimeMillis()
                val candidate = when (orientation) {
                    in 50..130 -> ActivityInfo.SCREEN_ORIENTATION_REVERSE_LANDSCAPE
                    in 230..310 -> ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
                    else -> null
                }

                if (candidate == null) {
                    pendingLandscape = null
                    return
                }
                if (pendingLandscape != candidate) {
                    pendingLandscape = candidate
                    pendingLandscapeSince = now
                    return
                }
                if (requestedOrientation != candidate &&
                    now - pendingLandscapeSince >= 250 &&
                    now - lastOrientationChangeTime >= 500) {
                    requestedOrientation = candidate
                    lastOrientationChangeTime = now
                    pendingLandscape = null
                }
            }
        }.also { if (it.canDetectOrientation()) it.enable() }
    }

    private fun disableLandscapeRotation() {
        landscapeListener?.disable()
        landscapeListener = null
    }

    private fun buildPiPParams(isPlaying: Boolean): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return null
        val prevIntent = PendingIntent.getBroadcast(
            this, 101,
            Intent(ACTION_PIP_CONTROL).apply {
                `package` = packageName
                putExtra(EXTRA_CONTROL_TYPE, "prev")
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val prevAction = RemoteAction(
            Icon.createWithResource(this, android.R.drawable.ic_media_previous),
            "Previous",
            "Previous Episode",
            prevIntent
        )

        val playPauseIcon = if (isPlaying) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play
        val playPauseTitle = if (isPlaying) "Pause" else "Play"
        val playPauseIntent = PendingIntent.getBroadcast(
            this, 102,
            Intent(ACTION_PIP_CONTROL).apply {
                `package` = packageName
                putExtra(EXTRA_CONTROL_TYPE, "play_pause")
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val playPauseAction = RemoteAction(
            Icon.createWithResource(this, playPauseIcon),
            playPauseTitle,
            playPauseTitle,
            playPauseIntent
        )

        val nextIntent = PendingIntent.getBroadcast(
            this, 103,
            Intent(ACTION_PIP_CONTROL).apply {
                `package` = packageName
                putExtra(EXTRA_CONTROL_TYPE, "next")
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val nextAction = RemoteAction(
            Icon.createWithResource(this, android.R.drawable.ic_media_next),
            "Next",
            "Next Episode",
            nextIntent
        )

        val actions = listOf(prevAction, playPauseAction, nextAction)
        val builder = PictureInPictureParams.Builder()
            .setActions(actions)
        try {
            builder.setAspectRatio(Rational(16, 9))
        } catch (_: Exception) {}
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(shouldInterceptVolumeKeys)
            builder.setSeamlessResizeEnabled(true)
        }
        return builder.build()
    }

    private fun updatePiPActions(isPlaying: Boolean) {
        pipIsPlaying = isPlaying
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                val params = buildPiPParams(isPlaying)
                if (params != null) {
                    setPictureInPictureParams(params)
                }
            } catch (_: Exception) {}
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val pipFilter = IntentFilter(ACTION_PIP_CONTROL)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(pipReceiver, pipFilter, Context.RECEIVER_EXPORTED)
        } else {
            registerReceiver(pipReceiver, pipFilter)
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shonenx/orientation")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sensorLandscape" -> {
                        requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
                        enableLandscapeRotation()
                        hideSystemBars()
                        result.success(null)
                    }
                    "lockCurrent" -> {
                        disableLandscapeRotation()
                        val rotation = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                            display?.rotation
                        } else {
                            @Suppress("DEPRECATION")
                            windowManager.defaultDisplay.rotation
                        }
                        requestedOrientation =
                            if (rotation == android.view.Surface.ROTATION_270)
                                ActivityInfo.SCREEN_ORIENTATION_REVERSE_LANDSCAPE
                            else ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
                        hideSystemBars()
                        result.success(null)
                    }
                    "toggleLandscape" -> {
                        requestedOrientation =
                            if (requestedOrientation == ActivityInfo.SCREEN_ORIENTATION_REVERSE_LANDSCAPE)
                                ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
                            else ActivityInfo.SCREEN_ORIENTATION_REVERSE_LANDSCAPE
                        hideSystemBars()
                        result.success(null)
                    }
                    "landscapeLeft" -> {
                        disableLandscapeRotation()
                        requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
                        hideSystemBars()
                        result.success(null)
                    }
                    "landscapeRight" -> {
                        disableLandscapeRotation()
                        requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_REVERSE_LANDSCAPE
                        hideSystemBars()
                        result.success(null)
                    }
                    "portrait" -> {
                        disableLandscapeRotation()
                        requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
                        showSystemBars()
                        result.success(null)
                    }
                    "hideSystemBars" -> {
                        hideSystemBars()
                        result.success(null)
                    }
                    "showSystemBars" -> {
                        showSystemBars()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "anidash/launcher_icon")
            .setMethodCallHandler { call, result ->
                if (call.method != "setMode") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val selected = when (call.argument<String>("mode")) {
                    "dark", "white" -> "LauncherDark"
                    "light", "black" -> "LauncherLight"
                    else -> "LauncherDynamic"
                }
                listOf("LauncherDynamic", "LauncherLight", "LauncherDark").forEach { alias ->
                    packageManager.setComponentEnabledSetting(
                        ComponentName(this, "$packageName.$alias"),
                        if (alias == selected) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                        else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                        PackageManager.DONT_KILL_APP
                    )
                }
                result.success(null)
            }

        volumeChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shonenx/volume").apply {
                setMethodCallHandler { call, result ->
                    when (call.method) {
                        "enableIntercept" -> {
                            shouldInterceptVolumeKeys = true
                            interceptVolumeKeys = true
                            updatePiPActions(pipIsPlaying)
                            result.success(null)
                        }
                        "disableIntercept" -> {
                            shouldInterceptVolumeKeys = false
                            interceptVolumeKeys = false
                            updatePiPActions(pipIsPlaying)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                }
            }

        val displayManager = getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager
        if (displayListener == null && displayManager != null) {
            displayListener = object : DisplayManager.DisplayListener {
                override fun onDisplayAdded(displayId: Int) { updateSecureFlag() }
                override fun onDisplayRemoved(displayId: Int) { updateSecureFlag() }
                override fun onDisplayChanged(displayId: Int) { updateSecureFlag() }
            }
            displayManager.registerDisplayListener(displayListener, null)
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shonenx/security")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecureFlag" -> {
                        isScreenshotPrivacyEnabled = call.argument<Boolean>("enable") ?: false
                        updateSecureFlag()
                        result.success(null)
                    }
                    "setRecentAppsPrivacy" -> {
                        isRecentAppsPrivacyEnabled = call.argument<Boolean>("enable") ?: true
                        updateSecureFlag()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "anidash/updater")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "markUpdateInstall" -> {
                        updateTaskPrefs.edit()
                            .putBoolean("deduplicate_after_install", true)
                            .apply()
                        result.success(true)
                    }
                    "canInstallPackages" -> result.success(
                        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                            packageManager.canRequestPackageInstalls()
                    )
                    "openInstallPermission" -> {
                        startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                            data = Uri.parse("package:$packageName")
                        })
                        result.success(true)
                    }
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        val apk = path?.let(::File)
                        if (apk == null || !apk.exists() || apk.length() == 0L) {
                            result.error("INVALID_APK", "Downloaded APK is missing or empty", null)
                        } else {
                            try {
                                val uri = FileProvider.getUriForFile(
                                    this,
                                    "$packageName.fileprovider",
                                    apk
                                )
                                val intent = Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(uri, "application/vnd.android.package-archive")
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                    addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                    addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)
                                }

                                val resolveInfoList = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                    packageManager.queryIntentActivities(
                                        intent,
                                        PackageManager.ResolveInfoFlags.of(PackageManager.MATCH_DEFAULT_ONLY.toLong())
                                    )
                                } else {
                                    @Suppress("DEPRECATION")
                                    packageManager.queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY)
                                }

                                for (resolveInfo in resolveInfoList) {
                                    grantUriPermission(
                                        resolveInfo.activityInfo.packageName,
                                        uri,
                                        Intent.FLAG_GRANT_READ_URI_PERMISSION
                                    )
                                }

                                startActivity(intent)
                                result.success(true)
                                Handler(Looper.getMainLooper()).postDelayed({
                                    if (!isFinishing) finishAndRemoveTask()
                                }, 250L)
                            } catch (e: Exception) {
                                result.error("INSTALL_FAILED", e.localizedMessage, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "anidash/media_muxer")
            .setMethodCallHandler { call, result ->
                if (call.method == "muxVideoAndAudio") {
                    val videoPath = call.argument<String>("videoPath")
                    val audioPath = call.argument<String>("audioPath")
                    val outputPath = call.argument<String>("outputPath")
                    if (videoPath.isNullOrBlank() ||
                        audioPath.isNullOrBlank() ||
                        outputPath.isNullOrBlank()
                    ) {
                        result.error(
                            "INVALID_ARGS",
                            "videoPath, audioPath, and outputPath are required",
                            null,
                        )
                        return@setMethodCallHandler
                    }
                    muxExecutor.execute {
                        try {
                            HlsMediaMuxer.muxVideoAndAudio(videoPath, audioPath, outputPath)
                            runOnUiThread { result.success(true) }
                        } catch (e: Throwable) {
                            runOnUiThread {
                                result.error("MUX_FAILED", e.message ?: e.javaClass.simpleName, null)
                            }
                        }
                    }
                } else {
                    result.notImplemented()
                }
            }

        audioFocusChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shonenx/audio_focus").apply {
                setMethodCallHandler { call, result ->
                    when (call.method) {
                        "requestAudioFocus" -> result.success(requestAudioFocus())
                        "abandonAudioFocus" -> {
                            abandonAudioFocus()
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                }
            }

        pipChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "shonenx/pip")
        pipChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "enterPiP" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        try {
                            val isPlaying = call.argument<Boolean>("isPlaying") ?: pipIsPlaying
                            pipIsPlaying = isPlaying
                            val params = buildPiPParams(isPlaying) ?: PictureInPictureParams.Builder().build()
                            val success = enterPictureInPictureMode(params)
                            result.success(success)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    } else {
                        result.success(false)
                    }
                }
                "updatePlaybackState" -> {
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: true
                    updatePiPActions(isPlaying)
                    result.success(null)
                }
                "exitPiP" -> {
                    try {
                        val intent = Intent(this@MainActivity, MainActivity::class.java).apply {
                            flags = Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or Intent.FLAG_ACTIVITY_SINGLE_TOP
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "closePiP" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N && isInPictureInPictureMode) {
                            moveTaskToBack(true)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "isPiP" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                        result.success(isInPictureInPictureMode)
                    } else {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: android.content.res.Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipChannel?.invokeMethod("onPiPChanged", isInPictureInPictureMode)
        if (isInPictureInPictureMode) {
            updatePiPActions(pipIsPlaying)
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (shouldInterceptVolumeKeys && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            try {
                pipChannel?.invokeMethod("onPiPChanged", true)
                val params = buildPiPParams(pipIsPlaying) ?: PictureInPictureParams.Builder().build()
                enterPictureInPictureMode(params)
            } catch (_: Exception) {}
        }
    }

    override fun onResume() {
        super.onResume()
        isInForeground = true
        updateSecureFlag()
        removeOldUpdateTasks()
        if (shouldInterceptVolumeKeys) {
            interceptVolumeKeys = true
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && shouldInterceptVolumeKeys) {
            interceptVolumeKeys = true
        }
    }

    override fun onPause() {
        isInForeground = false
        // Set secure before Android captures the Recents task snapshot.
        updateSecureFlag()
        interceptVolumeKeys = false
        try {
            val lp = window.attributes
            lp.screenBrightness = android.view.WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
            window.attributes = lp
        } catch (_: Exception) {}
        super.onPause()
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (interceptVolumeKeys) {
            when (keyCode) {
                KeyEvent.KEYCODE_VOLUME_UP, KeyEvent.KEYCODE_VOLUME_DOWN -> return true
            }
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onKeyUp(keyCode: Int, event: KeyEvent?): Boolean {
        if (interceptVolumeKeys) {
            when (keyCode) {
                KeyEvent.KEYCODE_VOLUME_UP, KeyEvent.KEYCODE_VOLUME_DOWN -> return true
            }
        }
        return super.onKeyUp(keyCode, event)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (interceptVolumeKeys) {
            when (event.keyCode) {
                KeyEvent.KEYCODE_VOLUME_UP -> {
                    if (event.action == KeyEvent.ACTION_DOWN) {
                        val manager = audioManager ?: getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        manager.adjustStreamVolume(
                            AudioManager.STREAM_MUSIC,
                            AudioManager.ADJUST_RAISE,
                            AudioManager.FLAG_REMOVE_SOUND_AND_VIBRATE
                        )
                        val max = manager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                        val current = manager.getStreamVolume(AudioManager.STREAM_MUSIC)
                        volumeChannel?.invokeMethod("volumeChanged", current.toDouble() / max.toDouble())
                    }
                    return true
                }
                KeyEvent.KEYCODE_VOLUME_DOWN -> {
                    if (event.action == KeyEvent.ACTION_DOWN) {
                        val manager = audioManager ?: getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        manager.adjustStreamVolume(
                            AudioManager.STREAM_MUSIC,
                            AudioManager.ADJUST_LOWER,
                            AudioManager.FLAG_REMOVE_SOUND_AND_VIBRATE
                        )
                        val max = manager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                        val current = manager.getStreamVolume(AudioManager.STREAM_MUSIC)
                        volumeChannel?.invokeMethod("volumeChanged", current.toDouble() / max.toDouble())
                    }
                    return true
                }
            }
        }
        return super.dispatchKeyEvent(event)
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        handleIncomingIntent(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        handleIncomingIntent(intent)
        super.onNewIntent(intent)
        setIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        if (intent == null) return
        if (intent.data == null) {
            val animeId = intent.getStringExtra("anime_id")
            val animeTitle = intent.getStringExtra("anime_title")
            val season = if (intent.hasExtra("season_number")) intent.getIntExtra("season_number", 1) else null
            val episode = if (intent.hasExtra("episode_number")) intent.getIntExtra("episode_number", 1) else null
            if (!animeId.isNullOrBlank() || !animeTitle.isNullOrBlank()) {
                val uriBuilder = java.lang.StringBuilder("anidash://anime?")
                if (!animeId.isNullOrBlank()) uriBuilder.append("id=").append(Uri.encode(animeId)).append("&")
                if (!animeTitle.isNullOrBlank()) uriBuilder.append("title=").append(Uri.encode(animeTitle)).append("&")
                if (season != null) uriBuilder.append("season=").append(season).append("&")
                if (episode != null) uriBuilder.append("episode=").append(episode).append("&")
                intent.data = Uri.parse(uriBuilder.toString().trimEnd('&', '?'))
            }
        }
    }

    override fun onDestroy() {
        disableLandscapeRotation()
        stopCallStateMonitor()
        abandonAudioFocus()
        try {
            val lp = window.attributes
            lp.screenBrightness = android.view.WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
            window.attributes = lp
        } catch (_: Exception) {}
        try {
            unregisterReceiver(pipReceiver)
        } catch (_: Exception) {}
        muxExecutor.shutdownNow()
        super.onDestroy()
    }
}

