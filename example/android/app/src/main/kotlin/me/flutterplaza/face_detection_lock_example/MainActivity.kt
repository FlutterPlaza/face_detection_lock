package me.flutterplaza.face_detection_lock_example

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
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
