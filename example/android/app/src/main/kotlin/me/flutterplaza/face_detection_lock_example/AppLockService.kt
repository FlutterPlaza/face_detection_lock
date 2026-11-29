package me.flutterplaza.face_detection_lock_example

import android.accessibilityservice.AccessibilityService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.view.accessibility.AccessibilityEvent

/**
 * Watches which app is in the foreground and shows the face lock screen
 * whenever a locked app is opened. An app stays unlocked until you leave
 * it or the screen turns off.
 */
class AppLockService : AccessibilityService() {

    companion object {
        @Volatile
        var instance: AppLockService? = null
            private set

        private val unlocked = mutableSetOf<String>()

        fun markUnlocked(pkg: String) = synchronized(unlocked) { unlocked.add(pkg) }

        private fun isUnlocked(pkg: String) = synchronized(unlocked) { pkg in unlocked }

        /** Locks the phone using the accessibility global action (Android 9+). */
        fun lockScreen(): Boolean {
            val service = instance ?: return false
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return false
            return service.performGlobalAction(GLOBAL_ACTION_LOCK_SCREEN)
        }
    }

    private var currentPkg: String? = null

    private val screenOffReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            synchronized(unlocked) { unlocked.clear() }
            currentPkg = null
        }
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
        registerReceiver(screenOffReceiver, IntentFilter(Intent.ACTION_SCREEN_OFF))
    }

    override fun onDestroy() {
        instance = null
        try {
            unregisterReceiver(screenOffReceiver)
        } catch (_: Exception) {
        }
        super.onDestroy()
    }

    override fun onInterrupt() {}

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        if (event.eventType != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) return
        val pkg = event.packageName?.toString() ?: return
        val cls = event.className?.toString() ?: return
        if (pkg == packageName) return // our own lock screen / settings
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

    private fun isActivity(pkg: String, cls: String): Boolean = try {
        packageManager.getActivityInfo(ComponentName(pkg, cls), 0)
        true
    } catch (_: Exception) {
        false
    }
}
