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
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/** Bridge between the Flutter UI and the native lock services. */
object SystemChannel {
    private const val NAME = "face_lock/system"
    private const val CAMERA_REQUEST = 100

    private var pendingCameraResult: MethodChannel.Result? = null

    /** Forwarded from the activities' onRequestPermissionsResult. */
    fun onPermissionResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != CAMERA_REQUEST) return
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        pendingCameraResult?.success(if (granted) "granted" else "denied")
        pendingCameraResult = null
    }

    fun register(activity: Activity, engine: FlutterEngine) {
        registerEngineEvents(activity, engine)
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
                "ensureCamera" -> {
                    if (activity.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
                        result.success("granted")
                    } else {
                        pendingCameraResult?.success("denied")
                        pendingCameraResult = result
                        activity.requestPermissions(arrayOf(Manifest.permission.CAMERA), CAMERA_REQUEST)
                    }
                }
                "hasFace" -> result.success(FaceEngine.hasOwner(ctx))
                "clearFace" -> {
                    FaceEngine.clearOwner(ctx)
                    result.success(null)
                }
                "startEnroll" -> {
                    FaceEngine.init(ctx)
                    FaceEngine.startEnroll { ok, error ->
                        enrollResult?.invoke(ok, error)
                    }
                    result.success(null)
                }
                "cancelEnroll" -> {
                    FaceEngine.cancelEnroll()
                    result.success(null)
                }
                "setThreshold" -> {
                    Store.setMatchThreshold(ctx, (call.argument<Double>("value") ?: 0.5).toFloat())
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
                    if (call.argument<Boolean>("device") == true && activity is LockActivity) {
                        activity.unlockDevice()
                    } else {
                        call.argument<String>("pkg")?.takeIf { it.isNotEmpty() }?.let {
                            AppLockService.markUnlocked(it)
                        }
                        activity.finish()
                    }
                    result.success(null)
                }
                "setFaceScreenLock" -> {
                    Store.setFaceScreenLock(
                        ctx,
                        call.argument<Boolean>("enabled") == true,
                        call.argument<Boolean>("pickup") != false
                    )
                    AppLockService.refresh()
                    result.success(null)
                }
                "openSecuritySettings" -> {
                    activity.startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS))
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

    /** Delivers the enrollment result to the active event stream. */
    @Volatile
    private var enrollResult: ((Boolean, String?) -> Unit)? = null

    /** Streams FaceEngine results (with preview images) to Flutter. */
    private fun registerEngineEvents(activity: Activity, engine: FlutterEngine) {
        EventChannel(engine.dartExecutor.binaryMessenger, "face_lock/engine")
            .setStreamHandler(object : EventChannel.StreamHandler {
                private var listener: FaceEngine.Listener? = null

                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    val l = object : FaceEngine.Listener {
                        override val wantsPreview = true
                        override fun onFrame(result: FrameResult) {
                            val map = mapOf(
                                "faces" to result.faces,
                                "similarity" to result.bestSimilarity.toDouble(),
                                "owner" to result.ownerPresent,
                                "stranger" to result.strangerPresent,
                                "preview" to result.preview,
                                "enrollProgress" to result.enrollProgress,
                                "enrollTotal" to result.enrollTotal,
                                "error" to result.error,
                            )
                            activity.runOnUiThread { events.success(map) }
                        }
                    }
                    listener = l
                    enrollResult = { ok, error ->
                        activity.runOnUiThread {
                            events.success(mapOf("enrollDone" to ok, "error" to error))
                        }
                    }
                    FaceEngine.addListener(activity, l)
                }

                override fun onCancel(arguments: Any?) {
                    listener?.let { FaceEngine.removeListener(it) }
                    listener = null
                }
            })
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
        "hasFace" to Store.hasFace(a),
        "faceScreenLock" to Store.faceScreenLock(a),
        "pickupWake" to Store.pickupWake(a),
        "systemLockSecure" to (a.getSystemService(Activity.KEYGUARD_SERVICE) as android.app.KeyguardManager).isDeviceSecure,
        "threshold" to Store.matchThreshold(a).toDouble(),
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
