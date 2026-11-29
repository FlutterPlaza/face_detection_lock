package me.flutterplaza.face_detection_lock_example

import android.app.KeyguardManager
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/** Full-screen face check shown on top of a locked app. */
class LockActivity : FlutterActivity() {
    companion object {
        const val EXTRA_PKG = "pkg"
        const val EXTRA_LABEL = "label"
        const val EXTRA_DEVICE = "device"

        /** A face screen lock activity currently exists. */
        @Volatile
        var deviceLockAlive = false
            private set
    }

    private val deviceMode get() = intent.getBooleanExtra(EXTRA_DEVICE, false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (deviceMode) {
            deviceLockAlive = true
            // Show over the system lock screen and turn the screen on.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                setShowWhenLocked(true)
                setTurnScreenOn(true)
            } else {
                @Suppress("DEPRECATION")
                window.addFlags(
                    WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                        WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                )
            }
        }
    }

    /** Owner verified: open the phone. */
    fun unlockDevice() {
        AppLockService.deviceUnlocked()
        val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            km.requestDismissKeyguard(this, null)
        }
        finish()
    }

    override fun getInitialRoute(): String {
        if (deviceMode) return "/lock?device=1"
        val pkg = intent.getStringExtra(EXTRA_PKG) ?: ""
        val label = intent.getStringExtra(EXTRA_LABEL) ?: pkg
        return "/lock?pkg=${Uri.encode(pkg)}&label=${Uri.encode(label)}"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        SystemChannel.register(this, flutterEngine)
    }

    override fun onDestroy() {
        if (deviceMode) deviceLockAlive = false
        super.onDestroy()
    }

    override fun onResume() {
        super.onResume()
        GuardService.setOwnUiVisible(true)
    }

    override fun onPause() {
        GuardService.setOwnUiVisible(false)
        super.onPause()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        SystemChannel.onPermissionResult(requestCode, grantResults)
    }
}
