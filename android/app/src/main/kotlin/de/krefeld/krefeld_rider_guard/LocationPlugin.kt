package de.krefeld.krefeld_rider_guard

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationManager
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * The Flutter <-> Android bridge for the native location session
 * (PRD §12.2–§12.3).
 *
 * It implements exactly the surface `NativeLocationProvider` expects, so the
 * Dart side is the same whether it runs against this bridge or the iOS one:
 *
 *  - `MethodChannel("de.krefeld.rider_guard/location")`
 *      isServiceEnabled, checkPermission, requestPermission, openLocationSettings,
 *      sessionActive, startSession, applyPolicy, stopSession, diagnostics
 *  - `EventChannel("de.krefeld.rider_guard/location_fixes")`   — one map per fix
 *  - `EventChannel("de.krefeld.rider_guard/location_session")` — session state
 *
 * The bridge is deliberately thin: it starts/stops the foreground service and
 * reports permissions. All acquisition lives in [LocationForegroundService].
 */
class LocationPlugin : FlutterPlugin, ActivityAware, MethodChannel.MethodCallHandler,
    PluginRegistry.RequestPermissionsResultListener {

    private var context: Context? = null
    private var activity: Activity? = null
    private var methodChannel: MethodChannel? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    /**
     * Whether a runtime permission has been requested since this process
     * started. Android exposes no per-process "notDetermined" flag, and asking
     * twice is harmless; this only sharpens the denied/deniedForever wording.
     */
    private var hasRequestedPermission = false

    // --- FlutterPlugin -------------------------------------------------------

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        val messenger = binding.binaryMessenger
        methodChannel = MethodChannel(messenger, METHOD_CHANNEL).apply {
            setMethodCallHandler(this@LocationPlugin)
        }
        EventChannel(messenger, FIXES_CHANNEL).setStreamHandler(fixStreamHandler)
        EventChannel(messenger, SESSION_CHANNEL).setStreamHandler(sessionStreamHandler)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        // The event sinks belong to the engine that is going away. The
        // acquisition session deliberately keeps running.
        LocationEngine.attachFixSink(null)
        LocationEngine.attachSessionSink(null)
        context = null
    }

    // --- ActivityAware -------------------------------------------------------

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        onAttachedToActivity(binding)
    }

    override fun onDetachedFromActivity() {
        activity = null
    }

    // --- Event channels ------------------------------------------------------

    private val fixStreamHandler = object : EventChannel.StreamHandler {
        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
            LocationEngine.attachFixSink(events)
        }

        override fun onCancel(arguments: Any?) {
            LocationEngine.attachFixSink(null)
        }
    }

    private val sessionStreamHandler = object : EventChannel.StreamHandler {
        override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
            LocationEngine.attachSessionSink(events)
        }

        override fun onCancel(arguments: Any?) {
            LocationEngine.attachSessionSink(null)
        }
    }

    // --- Method channel ------------------------------------------------------

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isServiceEnabled" -> result.success(isLocationServiceEnabled())
            "checkPermission" -> result.success(currentPermissionState())
            "requestPermission" ->
                requestPermission(call.argument<Boolean>("background") ?: false, result)
            "openLocationSettings" -> {
                openLocationSettings()
                result.success(null)
            }
            "sessionActive" -> result.success(LocationEngine.sessionActive)
            "startSession" -> startSession(call.arguments, result)
            "applyPolicy" -> applyPolicy(call.arguments, result)
            "stopSession" -> {
                stopSession()
                result.success(null)
            }
            "diagnostics" -> result.success(diagnosticsMap())
            else -> result.notImplemented()
        }
    }

    private fun startSession(arguments: Any?, result: MethodChannel.Result) {
        val policy = LocationPolicy.fromWire(arguments as? Map<*, *> ?: emptyMap<Any, Any>())
        LocationEngine.policy = policy

        val ctx = context
        if (ctx == null) {
            result.error("no_context", "The Android context is unavailable.", null)
            return
        }
        val intent = Intent(ctx, LocationForegroundService::class.java).apply {
            action = LocationForegroundService.ACTION_START
            putExtra(LocationForegroundService.EXTRA_POLICY, policy.toBundle())
        }
        try {
            // startForegroundService is idempotent: a second call reaches the
            // same service instance, so re-opening the UI never spawns a second
            // monitoring session.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                ctx.startForegroundService(intent)
            } else {
                ctx.startService(intent)
            }
            result.success(null)
        } catch (error: Exception) {
            LocationEngine.onError("Unable to start background monitoring: ${error.message}")
            result.error("start_failed", error.message, null)
        }
    }

    private fun applyPolicy(arguments: Any?, result: MethodChannel.Result) {
        val policy = LocationPolicy.fromWire(arguments as? Map<*, *> ?: emptyMap<Any, Any>())
        LocationEngine.policy = policy

        val ctx = context
        if (ctx == null || !LocationEngine.sessionActive) {
            // Nothing is running: the next startSession carries the policy.
            result.success(null)
            return
        }
        val intent = Intent(ctx, LocationForegroundService::class.java).apply {
            action = LocationForegroundService.ACTION_APPLY_POLICY
            putExtra(LocationForegroundService.EXTRA_POLICY, policy.toBundle())
        }
        try {
            ctx.startService(intent)
            result.success(null)
        } catch (error: Exception) {
            result.error("apply_failed", error.message, null)
        }
    }

    private fun stopSession() {
        val ctx = context
        if (ctx != null) {
            try {
                ctx.stopService(Intent(ctx, LocationForegroundService::class.java))
            } catch (_: Exception) {
                // Nothing to stop.
            }
        }
        LocationEngine.setSessionState(LocationEngine.STATE_INACTIVE)
    }

    // --- Permissions ---------------------------------------------------------

    private fun requestPermission(background: Boolean, result: MethodChannel.Result) {
        val act = activity
        if (act == null) {
            result.success(currentPermissionState())
            return
        }

        val state = currentPermissionState()
        if (background) {
            if (state == PERMISSION_ALWAYS) {
                result.success(state)
                return
            }
            // Android 10+ requires ACCESS_BACKGROUND_LOCATION to be requested
            // on its own; on Android 11+ the system routes the rider to a
            // settings page. The result still arrives here.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                hasRequestedPermission = true
                pendingPermissionResult = result
                ActivityCompat.requestPermissions(
                    act,
                    arrayOf(Manifest.permission.ACCESS_BACKGROUND_LOCATION),
                    REQUEST_BACKGROUND,
                )
                return
            }
            result.success(state)
            return
        }

        if (state == PERMISSION_WHILE_IN_USE || state == PERMISSION_ALWAYS) {
            result.success(state)
            return
        }
        hasRequestedPermission = true
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            act,
            arrayOf(
                Manifest.permission.ACCESS_FINE_LOCATION,
                Manifest.permission.ACCESS_COARSE_LOCATION,
            ),
            REQUEST_FOREGROUND,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_FOREGROUND && requestCode != REQUEST_BACKGROUND) return false
        val result = pendingPermissionResult ?: return true
        pendingPermissionResult = null
        result.success(currentPermissionState())
        return true
    }

    /**
     * Maps the Android grant onto the platform-independent states. Android has
     * no exact "deniedForever"; it is inferred from the absence of a rationale
     * once a request has been made, which is the only signal the platform gives.
     */
    private fun currentPermissionState(): String {
        val fine = hasPermission(Manifest.permission.ACCESS_FINE_LOCATION)
        val coarse = hasPermission(Manifest.permission.ACCESS_COARSE_LOCATION)
        val background = hasPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION)
        LocationEngine.approximateOnly = coarse && !fine

        return when {
            (fine || coarse) && background -> PERMISSION_ALWAYS
            fine || coarse -> PERMISSION_WHILE_IN_USE
            !hasRequestedPermission -> PERMISSION_NOT_DETERMINED
            !shouldShowRationale() -> PERMISSION_DENIED_FOREVER
            else -> PERMISSION_DENIED
        }
    }

    private fun hasPermission(permission: String): Boolean {
        val ctx = context ?: return false
        return ContextCompat.checkSelfPermission(ctx, permission) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun shouldShowRationale(): Boolean {
        val act = activity ?: return false
        return ActivityCompat.shouldShowRequestPermissionRationale(
            act,
            Manifest.permission.ACCESS_FINE_LOCATION,
        ) || ActivityCompat.shouldShowRequestPermissionRationale(
            act,
            Manifest.permission.ACCESS_COARSE_LOCATION,
        )
    }

    // --- Device state --------------------------------------------------------

    private fun isLocationServiceEnabled(): Boolean {
        val ctx = context ?: return false
        val manager = ctx.getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            manager.isLocationEnabled
        } else {
            @Suppress("DEPRECATION")
            manager.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                manager.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
        }
    }

    private fun openLocationSettings() {
        val ctx = context ?: return
        try {
            ctx.startActivity(
                Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        } catch (_: Exception) {
            // No settings screen for location on this device; nothing to open.
        }
    }

    private fun diagnosticsMap(): Map<String, Any?> = hashMapOf(
        "sessionActive" to LocationEngine.sessionActive,
        "sessionState" to LocationEngine.sessionState,
        "permission" to currentPermissionState(),
        "serviceEnabled" to isLocationServiceEnabled(),
        "fixCount" to LocationEngine.fixCount,
        "approximateOnly" to LocationEngine.approximateOnly,
        "lastFixAtMs" to LocationEngine.lastFixAtMs,
        "lastError" to LocationEngine.lastError,
    )

    companion object {
        const val METHOD_CHANNEL = "de.krefeld.rider_guard/location"
        const val FIXES_CHANNEL = "de.krefeld.rider_guard/location_fixes"
        const val SESSION_CHANNEL = "de.krefeld.rider_guard/location_session"

        private const val REQUEST_FOREGROUND = 9021
        private const val REQUEST_BACKGROUND = 9022

        // Wire permission names: must match NativeLocationProvider._decodePermission.
        private const val PERMISSION_ALWAYS = "always"
        private const val PERMISSION_WHILE_IN_USE = "whileInUse"
        private const val PERMISSION_DENIED_FOREVER = "deniedForever"
        private const val PERMISSION_DENIED = "denied"
        private const val PERMISSION_NOT_DETERMINED = "notDetermined"
    }
}
