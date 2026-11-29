package me.flutterplaza.face_detection_lock_example

import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/** Full-screen face check shown on top of a locked app. */
class LockActivity : FlutterActivity() {
    companion object {
        const val EXTRA_PKG = "pkg"
        const val EXTRA_LABEL = "label"
    }

    override fun getInitialRoute(): String {
        val pkg = intent.getStringExtra(EXTRA_PKG) ?: ""
        val label = intent.getStringExtra(EXTRA_LABEL) ?: pkg
        return "/lock?pkg=${Uri.encode(pkg)}&label=${Uri.encode(label)}"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        SystemChannel.register(this, flutterEngine)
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
