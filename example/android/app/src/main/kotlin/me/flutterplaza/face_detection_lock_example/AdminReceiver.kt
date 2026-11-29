package me.flutterplaza.face_detection_lock_example

import android.app.admin.DeviceAdminReceiver
import android.content.Context
import android.content.Intent

/** Device admin: lets the app lock the phone and blocks casual uninstalls. */
class AdminReceiver : DeviceAdminReceiver() {
    override fun onDisableRequested(context: Context, intent: Intent): CharSequence =
        "Face Lock will no longer be able to lock your phone."
}
