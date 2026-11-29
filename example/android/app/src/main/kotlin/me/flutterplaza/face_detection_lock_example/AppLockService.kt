package me.flutterplaza.face_detection_lock_example

import android.accessibilityservice.AccessibilityService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.SystemClock
import android.telecom.TelecomManager
import android.view.accessibility.AccessibilityEvent
import kotlin.math.abs
import kotlin.math.sqrt

/**
 * The always-on part of Face Lock (started by Android itself once the
 * accessibility service is turned on, also after a reboot):
 *
 *  - App Lock: shows the face check whenever a locked app is opened.
 *  - Face Screen Lock: when the screen turns off the phone becomes
 *    "face locked". When the screen turns on (or the phone is picked up)
 *    the face lock screen appears; only the owner's face or the backup PIN
 *    opens the phone. While face locked, every other app is blocked
 *    (calls and alarms are allowed).
 */
class AppLockService : AccessibilityService(), SensorEventListener {

    companion object {
        @Volatile
        var instance: AppLockService? = null
            private set

        /** The phone is locked by Face Screen Lock. */
        @Volatile
        var deviceLocked = false
            private set

        private val unlocked = mutableSetOf<String>()

        fun markUnlocked(pkg: String) = synchronized(unlocked) { unlocked.add(pkg) }

        private fun isUnlocked(pkg: String) = synchronized(unlocked) { pkg in unlocked }

        /** Called when the owner unlocks the face lock screen. */
        fun deviceUnlocked() {
            deviceLocked = false
        }

        /** Re-reads settings (e.g. pickup-to-wake switched on/off). */
        fun refresh() {
            instance?.updateSensors()
        }

        /** Locks the phone using the accessibility global action (Android 9+). */
        fun lockScreen(): Boolean {
            val service = instance ?: return false
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
            return service.performGlobalAction(GLOBAL_ACTION_LOCK_SCREEN)
        }

        private const val PICKUP_THRESHOLD = 2.5f // m/s² away from gravity
        private const val PICKUP_DEBOUNCE_MS = 4000L

        /** Apps that must keep working while the phone is face locked. */
        private val ALWAYS_ALLOWED = setOf(
            "com.android.phone",
            "com.android.server.telecom",
            "com.android.incallui",
            "com.samsung.android.incallui",
            "com.google.android.dialer",
            "com.android.dialer",
            "com.android.emergency",
            "com.google.android.deskclock",
            "com.android.deskclock",
            "com.sec.android.app.clockpackage",
            "com.android.systemui",
        )
    }

    private var currentPkg: String? = null
    private var screenOn = true
    private var lastWakeAt = 0L
    private var nearSomething = false
    private var sensorsOn = false
    private val sensorManager by lazy { getSystemService(Context.SENSOR_SERVICE) as SensorManager }

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                Intent.ACTION_SCREEN_OFF -> {
                    screenOn = false
                    synchronized(unlocked) { unlocked.clear() }
                    currentPkg = null
                    if (Store.faceScreenLock(this@AppLockService) && Store.canUnlock(this@AppLockService)) {
                        deviceLocked = true
                    }
                }
                Intent.ACTION_SCREEN_ON -> {
                    screenOn = true
                    if (deviceLocked) showDeviceLock()
                }
            }
            updateSensors()
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        // After a reboot the phone starts face locked.
        if (Store.faceScreenLock(this) && Store.canUnlock(this)) deviceLocked = true
        registerReceiver(screenReceiver, IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_SCREEN_ON)
        })
        updateSensors()
        if (deviceLocked) showDeviceLock()
    }

    override fun onDestroy() {
        instance = null
        try {
            unregisterReceiver(screenReceiver)
        } catch (_: Exception) {
        }
        sensorManager.unregisterListener(this)
        super.onDestroy()
    }

    override fun onInterrupt() {}

    // ---- window changes ------------------------------------------------------

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (event.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        val pkg = event.packageName?.toString() ?: return
        val cls = event.className?.toString() ?: return
        if (pkg == packageName) return // our own lock screen / settings

        if (deviceLocked) {
            if (!Store.faceScreenLock(this) || !Store.canUnlock(this)) {
                deviceLocked = false
            } else if (!isAllowedWhileLocked(pkg)) {
                if (isActivity(pkg, cls)) {
                    showDeviceLock()
                } else if (pkg == "com.android.systemui" || cls.contains("Notification")) {
                    closeNotificationShade()
                }
                return
            } else {
                return
            }
        }

        if (!isActivity(pkg, cls)) return // dialogs, keyboards, toasts...
        if (pkg == currentPkg) return

        // Leaving an app locks it again.
        currentPkg?.let { prev -> synchronized(unlocked) { unlocked.remove(prev) } }
        currentPkg = pkg

        if (!Store.appLockEnabled(this) || !Store.canUnlock(this)) return
        if (pkg !in Store.lockedApps(this) || isUnlocked(pkg)) return

        val label = try {
            packageManager.getApplicationLabel(packageManager.getApplicationInfo(pkg, 0)).toString()
        } catch (_: Exception) {
            pkg
        }
        startActivity(
            Intent(this, LockActivity::class.java)
                .putExtra(LockActivity.EXTRA_PKG, pkg)
                .putExtra(LockActivity.EXTRA_LABEL, label)
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TASK or
                        Intent.FLAG_ACTIVITY_NO_ANIMATION or
                        Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS
                )
        )
    }

    private fun isAllowedWhileLocked(pkg: String): Boolean {
        if (pkg in ALWAYS_ALLOWED && pkg != "com.android.systemui") return true
        val dialer = try {
            (getSystemService(Context.TELECOM_SERVICE) as TelecomManager).defaultDialerPackage
        } catch (_: Exception) {
            null
        }
        return pkg == dialer || pkg.contains("incallui")
    }

    private fun closeNotificationShade() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            performGlobalAction(GLOBAL_ACTION_DISMISS_NOTIFICATION_SHADE)
        } else {
            performGlobalAction(GLOBAL_ACTION_BACK)
        }
    }

    /** Shows the full-screen face lock (turns the screen on if needed). */
    private fun showDeviceLock() {
        // Bring an existing lock screen to the front instead of recreating it.
        val flags = if (LockActivity.deviceLockAlive) {
            Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        } else {
            Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
        }
        startActivity(
            Intent(this, LockActivity::class.java)
                .putExtra(LockActivity.EXTRA_DEVICE, true)
                .addFlags(
                    flags or
                        Intent.FLAG_ACTIVITY_NO_ANIMATION or
                        Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS
                )
        )
    }

    private fun isActivity(pkg: String, cls: String): Boolean = try {
        packageManager.getActivityInfo(ComponentName(pkg, cls), 0)
        true
    } catch (_: Exception) {
        false
    }

    // ---- pick up to wake -----------------------------------------------------

    private fun updateSensors() {
        val want = !screenOn && deviceLocked && Store.pickupWake(this)
        if (want == sensorsOn) return
        sensorsOn = want
        if (!want) {
            sensorManager.unregisterListener(this)
            return
        }
        val accel = sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER, true)
            ?: sensorManager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
        val prox = sensorManager.getDefaultSensor(Sensor.TYPE_PROXIMITY, true)
            ?: sensorManager.getDefaultSensor(Sensor.TYPE_PROXIMITY)
        accel?.let { sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL) }
        prox?.let { sensorManager.registerListener(this, it, SensorManager.SENSOR_DELAY_NORMAL) }
    }

    override fun onSensorChanged(event: SensorEvent) {
        when (event.sensor.type) {
            Sensor.TYPE_PROXIMITY -> nearSomething = event.values[0] < event.sensor.maximumRange
            Sensor.TYPE_ACCELEROMETER -> {
                if (screenOn || !deviceLocked || nearSomething) return
                val (x, y, z) = Triple(event.values[0], event.values[1], event.values[2])
                val g = sqrt(x * x + y * y + z * z)
                val now = SystemClock.elapsedRealtime()
                // Picked up: noticeable motion while the screen faces the user.
                if (abs(g - SensorManager.GRAVITY_EARTH) > PICKUP_THRESHOLD &&
                    now - lastWakeAt > PICKUP_DEBOUNCE_MS
                ) {
                    lastWakeAt = now
                    showDeviceLock()
                }
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
}
