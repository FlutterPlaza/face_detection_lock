package me.flutterplaza.face_detection_lock_example

import android.content.Context
import android.content.SharedPreferences

/** Settings shared between the Flutter UI and the native services. */
object Store {
    private fun prefs(c: Context): SharedPreferences =
        c.applicationContext.getSharedPreferences("face_lock", Context.MODE_PRIVATE)

    fun lockedApps(c: Context): Set<String> =
        prefs(c).getStringSet("locked_apps", emptySet()) ?: emptySet()

    fun setLockedApps(c: Context, apps: Collection<String>) =
        prefs(c).edit().putStringSet("locked_apps", apps.toSet()).apply()

    fun appLockEnabled(c: Context) = prefs(c).getBoolean("app_lock_enabled", false)
    fun setAppLockEnabled(c: Context, v: Boolean) =
        prefs(c).edit().putBoolean("app_lock_enabled", v).apply()

    fun hasFace(c: Context) = FaceStore.exists(c)

    /** Minimum similarity (0..1) for a face to count as the owner. */
    fun matchThreshold(c: Context) = prefs(c).getFloat("match_threshold", 0.5f)
    fun setMatchThreshold(c: Context, v: Float) =
        prefs(c).edit().putFloat("match_threshold", v).apply()

    fun hasPin(c: Context) = prefs(c).getBoolean("has_pin", false)
    fun setHasPin(c: Context, v: Boolean) = prefs(c).edit().putBoolean("has_pin", v).apply()

    /** App lock only engages when there is a way to unlock. */
    fun canUnlock(c: Context) = hasFace(c) || hasPin(c)

    /** Face Lock acts as the phone's lock screen. */
    fun faceScreenLock(c: Context) = prefs(c).getBoolean("face_screen_lock", false)

    /** Turn the screen on and check the face when the phone is picked up. */
    fun pickupWake(c: Context) = prefs(c).getBoolean("pickup_wake", true)

    fun setFaceScreenLock(c: Context, enabled: Boolean, pickup: Boolean) =
        prefs(c).edit().putBoolean("face_screen_lock", enabled).putBoolean("pickup_wake", pickup).apply()

    fun guardTimeoutSec(c: Context) = prefs(c).getInt("guard_timeout", 5)
    fun guardLockOnMultipleFaces(c: Context) = prefs(c).getBoolean("guard_multi", true)

    fun setGuardSettings(c: Context, timeoutSec: Int, multi: Boolean) =
        prefs(c).edit().putInt("guard_timeout", timeoutSec).putBoolean("guard_multi", multi).apply()
}
