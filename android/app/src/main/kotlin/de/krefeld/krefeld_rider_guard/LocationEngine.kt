package de.krefeld.krefeld_rider_guard

import android.location.Location
import android.os.Bundle
import io.flutter.plugin.common.EventChannel

/**
 * The battery/quality policy received from the Dart [BatteryPolicy.toWire]
 * contract (PRD §12.6). Keys are stable; the background-lifecycle guide
 * documents them.
 *
 * Every value is an engineering default chosen by Dart, never measured here.
 */
data class LocationPolicy(
    val accuracy: String,
    val distanceFilterMeters: Float,
    val intervalMs: Long,
    val activityType: String,
    val allowBackground: Boolean,
    val pauseAutomatically: Boolean,
    val showBackgroundIndicator: Boolean,
) {
    fun toBundle(): Bundle = Bundle().apply {
        putString(KEY_ACCURACY, accuracy)
        putFloat(KEY_DISTANCE_FILTER, distanceFilterMeters)
        putLong(KEY_INTERVAL_MS, intervalMs)
        putString(KEY_ACTIVITY_TYPE, activityType)
        putBoolean(KEY_ALLOW_BACKGROUND, allowBackground)
        putBoolean(KEY_PAUSE_AUTOMATICALLY, pauseAutomatically)
        putBoolean(KEY_SHOW_INDICATOR, showBackgroundIndicator)
    }

    companion object {
        const val KEY_ACCURACY = "accuracy"
        const val KEY_DISTANCE_FILTER = "distanceFilterMeters"
        const val KEY_INTERVAL_MS = "intervalMs"
        const val KEY_ACTIVITY_TYPE = "activityType"
        const val KEY_ALLOW_BACKGROUND = "allowBackground"
        const val KEY_PAUSE_AUTOMATICALLY = "pauseAutomatically"
        const val KEY_SHOW_INDICATOR = "showBackgroundIndicator"

        /** Matches Dart [BatteryPolicy.movingFar]: the "far from a feature" case. */
        val DEFAULT = LocationPolicy(
            accuracy = "high",
            distanceFilterMeters = 25f,
            intervalMs = 10_000L,
            activityType = "fitness",
            allowBackground = true,
            pauseAutomatically = false,
            showBackgroundIndicator = true,
        )

        fun fromWire(map: Map<*, *>): LocationPolicy = LocationPolicy(
            accuracy = map[KEY_ACCURACY] as? String ?: DEFAULT.accuracy,
            distanceFilterMeters = (map[KEY_DISTANCE_FILTER] as? Number)?.toFloat()
                ?: DEFAULT.distanceFilterMeters,
            intervalMs = (map[KEY_INTERVAL_MS] as? Number)?.toLong() ?: DEFAULT.intervalMs,
            activityType = map[KEY_ACTIVITY_TYPE] as? String ?: DEFAULT.activityType,
            allowBackground = map[KEY_ALLOW_BACKGROUND] as? Boolean ?: DEFAULT.allowBackground,
            pauseAutomatically = map[KEY_PAUSE_AUTOMATICALLY] as? Boolean
                ?: DEFAULT.pauseAutomatically,
            showBackgroundIndicator = map[KEY_SHOW_INDICATOR] as? Boolean
                ?: DEFAULT.showBackgroundIndicator,
        )

        fun fromBundle(bundle: Bundle?): LocationPolicy? {
            if (bundle == null) return null
            return LocationPolicy(
                accuracy = bundle.getString(KEY_ACCURACY) ?: DEFAULT.accuracy,
                distanceFilterMeters = bundle.getFloat(KEY_DISTANCE_FILTER, DEFAULT.distanceFilterMeters),
                intervalMs = bundle.getLong(KEY_INTERVAL_MS, DEFAULT.intervalMs),
                activityType = bundle.getString(KEY_ACTIVITY_TYPE) ?: DEFAULT.activityType,
                allowBackground = bundle.getBoolean(KEY_ALLOW_BACKGROUND, DEFAULT.allowBackground),
                pauseAutomatically = bundle.getBoolean(KEY_PAUSE_AUTOMATICALLY, DEFAULT.pauseAutomatically),
                showBackgroundIndicator = bundle.getBoolean(KEY_SHOW_INDICATOR, DEFAULT.showBackgroundIndicator),
            )
        }
    }
}

/**
 * Process-wide state shared between the Flutter channel bridge and the
 * foreground service.
 *
 * This object is the Android counterpart of the Dart provider's session: it
 * survives the Flutter interface closing, so re-opening the UI re-attaches to
 * the same session instead of starting a second one (PRD §12.2).
 *
 * It holds no travel history. [lastFixAtMs] is a single timestamp used only to
 * report staleness; coordinates are forwarded straight to the live event sink
 * and never retained (PRD §13).
 */
object LocationEngine {

    const val STATE_INACTIVE = "inactive"
    const val STATE_ACTIVE = "active"

    @Volatile
    var policy: LocationPolicy = LocationPolicy.DEFAULT

    @Volatile
    var sessionActive: Boolean = false
        private set

    @Volatile
    var sessionState: String = STATE_INACTIVE
        private set

    @Volatile
    var fixCount: Int = 0
        private set

    @Volatile
    var lastFixAtMs: Long? = null
        private set

    @Volatile
    var lastError: String? = null
        private set

    @Volatile
    var approximateOnly: Boolean = false

    private var fixSink: EventChannel.EventSink? = null
    private var sessionSink: EventChannel.EventSink? = null

    @Synchronized
    fun attachFixSink(sink: EventChannel.EventSink?) {
        fixSink = sink
    }

    @Synchronized
    fun attachSessionSink(sink: EventChannel.EventSink?) {
        sessionSink = sink
        // Replay the current state so a listener that attaches after the
        // session started still learns it is running.
        if (sink != null) safeSuccess(sink, mapOf("sessionState" to sessionState))
    }

    @Synchronized
    fun onFix(location: Location) {
        fixCount += 1
        val timeMs = if (location.time > 0L) location.time else System.currentTimeMillis()
        lastFixAtMs = timeMs
        // A delivered fix means the signal recovered.
        lastError = null

        val sink = fixSink ?: return
        @Suppress("DEPRECATION")
        val mocked = location.isFromMockProvider
        val payload = HashMap<String, Any?>(8)
        payload["latitude"] = location.latitude
        payload["longitude"] = location.longitude
        payload["timestampMs"] = timeMs
        payload["accuracyMeters"] = location.accuracy.toDouble()
        payload["altitudeMeters"] = location.altitude
        payload["speedMetersPerSecond"] = location.speed.toDouble()
        payload["headingDegrees"] = location.bearing.toDouble()
        payload["isMocked"] = mocked
        safeSuccess(sink, payload)
    }

    @Synchronized
    fun setSessionState(state: String) {
        sessionState = state
        sessionActive = state == STATE_ACTIVE
        val sink = sessionSink ?: return
        safeSuccess(sink, mapOf("sessionState" to state))
    }

    @Synchronized
    fun onError(message: String?) {
        lastError = message
    }

    private fun safeSuccess(sink: EventChannel.EventSink, payload: Any) {
        try {
            sink.success(payload)
        } catch (_: Exception) {
            // The Flutter engine may have detached between the check and the
            // call; a stale sink must never take down the acquisition session.
        }
    }
}
