package de.krefeld.krefeld_rider_guard

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationAvailability
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority

/**
 * The Android acquisition session (PRD §12.3).
 *
 * A correctly declared location foreground service keeps the process alive and
 * the Fused Location Provider delivering fixes while the screen is locked and
 * another app (Flink) is in front. It shows a persistent, truthful
 * notification for as long as it runs.
 *
 * The service owns the session, not the Flutter widget tree: the Dart engine
 * only reads fixes from it. Restart handling is [START_STICKY] — if the system
 * kills the process while monitoring, Android may recreate the service with a
 * null intent and it resumes with the last known policy. A user force-stop is
 * not recoverable by design; that is an operating-system limitation, not a
 * defect, and is recorded in the device-test report.
 */
class LocationForegroundService : Service() {

    companion object {
        const val ACTION_START = "de.krefeld.rider_guard.action.START"
        const val ACTION_APPLY_POLICY = "de.krefeld.rider_guard.action.APPLY_POLICY"
        const val ACTION_STOP = "de.krefeld.rider_guard.action.STOP"
        const val EXTRA_POLICY = "policy"

        private const val CHANNEL_ID = "rider_guard_monitoring"
        private const val NOTIFICATION_ID = 490001
    }

    private lateinit var fusedClient: FusedLocationProviderClient
    private var callback: LocationCallback? = null
    private var updatesRequested = false

    /** Started, never bound: there is no binder to leak. */
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        fusedClient = LocationServices.getFusedLocationProviderClient(this)
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopAcquisition()
                stopSelf()
                return START_NOT_STICKY
            }

            ACTION_APPLY_POLICY -> {
                LocationPolicy.fromBundle(intent.getBundleExtra(EXTRA_POLICY))?.let { policy ->
                    LocationEngine.policy = policy
                    if (updatesRequested) requestUpdates(policy)
                }
                return START_STICKY
            }

            else -> {
                // ACTION_START, or a null intent from a system restart after the
                // process was killed. Resume with the last known policy.
                val policy = LocationPolicy.fromBundle(intent?.getBundleExtra(EXTRA_POLICY))
                    ?: LocationEngine.policy
                LocationEngine.policy = policy
                if (!promoteToForeground()) {
                    // The OS refused a foreground start (e.g. a restart while the
                    // app is in the background). Monitoring cannot be honest, so
                    // stop rather than run without a foreground service and get
                    // killed silently.
                    stopSelf()
                    return START_NOT_STICKY
                }
                requestUpdates(policy)
                return START_STICKY
            }
        }
    }

    override fun onDestroy() {
        stopAcquisition()
        try {
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        } catch (_: Exception) {
            // Already detached from the foreground; nothing to remove.
        }
        super.onDestroy()
    }

    // --- acquisition ---------------------------------------------------------

    private fun requestUpdates(policy: LocationPolicy) {
        callback?.let { fusedClient.removeLocationUpdates(it) }
        callback = null

        val locationCallback = object : LocationCallback() {
            override fun onLocationResult(result: LocationResult) {
                for (location in result.locations) LocationEngine.onFix(location)
            }

            override fun onLocationAvailability(availability: LocationAvailability) {
                // GPS loss and recovery. The session stays active: the OS has not
                // stopped us, the sky is simply not visible. Dart decides how to
                // present a stale fix; we only report the raw signal state.
                if (availability.isLocationAvailable) {
                    LocationEngine.onError(null)
                } else {
                    LocationEngine.onError("Location temporarily unavailable (GPS signal lost).")
                }
            }
        }
        callback = locationCallback

        try {
            fusedClient.requestLocationUpdates(
                buildRequest(policy),
                locationCallback,
                Looper.getMainLooper(),
            )
            updatesRequested = true
            LocationEngine.setSessionState(LocationEngine.STATE_ACTIVE)
        } catch (error: SecurityException) {
            // The rider revoked permission while monitoring was running.
            updatesRequested = false
            LocationEngine.onError("Location permission was revoked: ${error.message}")
            LocationEngine.setSessionState(LocationEngine.STATE_INACTIVE)
        }
    }

    private fun stopAcquisition() {
        callback?.let {
            try {
                fusedClient.removeLocationUpdates(it)
            } catch (_: Exception) {
                // Nothing to remove.
            }
        }
        callback = null
        updatesRequested = false
        LocationEngine.setSessionState(LocationEngine.STATE_INACTIVE)
    }

    /**
     * Translates the Dart battery policy into a Fused Location Provider request.
     * Accuracy is never traded below what the policy asks for; cadence follows
     * the policy exactly (PRD §12.6).
     */
    private fun buildRequest(policy: LocationPolicy): LocationRequest {
        val priority = when (policy.accuracy) {
            "balanced" -> Priority.PRIORITY_BALANCED_POWER_ACCURACY
            "low" -> Priority.PRIORITY_LOW_POWER
            "passive" -> Priority.PRIORITY_PASSIVE
            else -> Priority.PRIORITY_HIGH_ACCURACY
        }
        val intervalMs = policy.intervalMs.coerceAtLeast(MIN_INTERVAL_MS)
        return LocationRequest.Builder(priority, intervalMs)
            .setMinUpdateIntervalMillis(intervalMs / 2)
            .setMinUpdateDistanceMeters(policy.distanceFilterMeters)
            .setWaitForAccurateLocation(false)
            .build()
    }

    // --- foreground notification --------------------------------------------

    private fun promoteToForeground(): Boolean {
        val notification = buildNotification()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                ServiceCompat.startForeground(
                    this,
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
            return true
        } catch (error: Exception) {
            // e.g. ForegroundServiceStartNotAllowedException when the system
            // restarts us while the app is in the background. Report honestly
            // rather than claiming to monitor.
            LocationEngine.onError("Unable to run background monitoring: ${error.message}")
            return false
        }
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Delivery monitoring",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Shown while Rider Guard watches for restricted pedestrian zones."
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildNotification(): Notification {
        val contentIntent = Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
        val pendingIntent = PendingIntent.getActivity(this, 0, contentIntent, pendingFlags)

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setContentTitle("Rider Guard is monitoring your route")
            .setContentText("Watching for restricted pedestrian zones")
            .setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setOngoing(true)
            .setShowWhen(false)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setContentIntent(pendingIntent)
            .build()
    }
}

private const val MIN_INTERVAL_MS = 1_000L
