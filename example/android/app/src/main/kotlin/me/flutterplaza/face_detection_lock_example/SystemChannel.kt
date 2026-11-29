package me.flutterplaza.face_detection_lock_example

import android.Manifest
import android.app.Activity
import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/** Bridge between the Flutter UI and the native lock services. */
object SystemChannel {
    private const val NAME = "face_lock/system"

    fun register(activity: Activity, engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, NAME).setMethodCallHandler { call, result ->
            val ctx = activity.applicationContext
            when (call.method) {
                "getStatus" -> result.success(status(activity))
                "setLockedApps" -> {
                    Store.setLockedApps(ctx, call.argument<List<String>>("apps") ?: emptyList())
                    result.success(null)
                }
                "setAppLockEnabled" -> {
                    Store.setAppLockEnabled(ctx, call.argument<Boolean>("enabled") == true)
                    result.success(null)
                }
                "setHasFace" -> {
                    Store.setHasFace(ctx, call.argument<Boolean>("value") == true)
                    result.success(null)
                }
                "setHasPin" -> {
                    Store.setHasPin(ctx, call.argument<Boolean>("value") == true)
                    result.success(null)
                }
                "setGuardSettings" -> {
                    Store.setGuardSettings(
                        ctx,
                        call.argument<Int>("timeout") ?: 10,
                        call.argument<Boolean>("multi") ?: true
                    )
                    result.success(null)
                }
                "openAccessibilitySettings" -> {
                    activity.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                    result.success(null)
                }
                "openAppInfo" -> {
                    activity.startActivity(
                        Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:${activity.packageName}")
                        )
                    )
                    result.success(null)
                }
                "requestAdmin" -> {
                    activity.startActivity(
                        Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN)
                            .putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, adminComponent(activity))
                            .putExtra(
                                DevicePolicyManager.EXTRA_ADD_EXPLANATION,
                                "Lets Face Lock lock your phone and prevents it from being uninstalled without your permission."
                            )
                    )
                    result.success(null)
                }
                "removeAdmin" -> {
                    dpm(activity).removeActiveAdmin(adminComponent(activity))
                    result.success(null)
                }
                "startGuard" -> {
                    val missing = mutableListOf<String>()
                    if (activity.checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
                        missing.add(Manifest.permission.CAMERA)
                    }
                    if (Build.VERSION.SDK_INT >= 33 &&
                        activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                    ) {
                        missing.add(Manifest.permission.POST_NOTIFICATIONS)
                    }
                    if (missing.contains(Manifest.permission.CAMERA)) {
                        activity.requestPermissions(missing.toTypedArray(), 7)
                        result.success(false)
                    } else {
                        if (missing.isNotEmpty()) activity.requestPermissions(missing.toTypedArray(), 8)
                        GuardService.start(activity)
                        result.success(true)
                    }
                }
                "stopGuard" -> {
                    GuardService.stop(activity)
                    result.success(null)
                }
                "lockNow" -> result.success(GuardService.lockPhone(activity))
                "getInstalledApps" -> Thread {
                    val apps = installedApps(activity)
                    activity.runOnUiThread { result.success(apps) }
                }.start()
                "unlocked" -> {
                    call.argument<String>("pkg")?.takeIf { it.isNotEmpty() }?.let {
                        AppLockService.markUnlocked(it)
                    }
                    activity.finish()
                    result.success(null)
                }
                "goHome" -> {
                    activity.startActivity(
                        Intent(Intent.ACTION_MAIN)
                            .addCategory(Intent.CATEGORY_HOME)
                            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                    activity.finish()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun dpm(a: Activity) = a.getSystemService(Activity.DEVICE_POLICY_SERVICE) as DevicePolicyManager
    private fun adminComponent(a: Activity) = ComponentName(a, AdminReceiver::class.java)

    private fun accessibilityEnabled(a: Activity): Boolean {
        val enabled = Settings.Secure.getString(
            a.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
        ) ?: return false
        val me = ComponentName(a, AppLockService::class.java)
        return enabled.split(':').any {
            ComponentName.unflattenFromString(it) == me
        }
    }

    private fun status(a: Activity): Map<String, Any> = mapOf(
        "accessibility" to accessibilityEnabled(a),
        "admin" to dpm(a).isAdminActive(adminComponent(a)),
        "guardRunning" to GuardService.isRunning,
        "appLockEnabled" to Store.appLockEnabled(a),
        "lockedApps" to Store.lockedApps(a).toList(),
        "guardTimeout" to Store.guardTimeoutSec(a),
        "guardMulti" to Store.guardLockOnMultipleFaces(a),
        "sdk" to Build.VERSION.SDK_INT,
    )

    private fun installedApps(a: Activity): List<Map<String, Any>> {
        val pm = a.packageManager
        val launcher = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        return pm.queryIntentActivities(launcher, 0)
            .map { it.activityInfo.applicationInfo }
            .distinctBy { it.packageName }
            .filter { it.packageName != a.packageName }
            .map { info ->
                mapOf(
                    "package" to info.packageName,
                    "name" to pm.getApplicationLabel(info).toString(),
                    "icon" to iconBytes(pm.getApplicationIcon(info)),
                )
            }
            .sortedBy { (it["name"] as String).lowercase() }
    }

    private fun iconBytes(d: android.graphics.drawable.Drawable): ByteArray {
        val size = 96
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        d.setBounds(0, 0, size, size)
        d.draw(canvas)
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
        return out.toByteArray()
    }
}
