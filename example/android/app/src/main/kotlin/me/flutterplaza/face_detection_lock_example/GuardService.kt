package me.flutterplaza.face_detection_lock_example

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.admin.DevicePolicyManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.annotation.OptIn
import androidx.camera.core.CameraSelector
import androidx.camera.core.ExperimentalGetImage
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleService
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions
import java.util.concurrent.Executors

/**
 * Guard mode: watches the front camera while the phone is in use and locks
 * the whole phone when nobody is looking at it for a while, or when more
 * than one face is looking at the screen.
 */
class GuardService : LifecycleService() {

    companion object {
        private const val CHANNEL_ID = "guard"
        private const val NOTIFICATION_ID = 42
        private const val ANALYZE_EVERY_MS = 500L

        @Volatile
        var instance: GuardService? = null
            private set

        val isRunning get() = instance != null

        /** Our own screens use the camera themselves, so guard pauses for them. */
        @Volatile
        private var ownUiVisible = false

        fun setOwnUiVisible(visible: Boolean) {
            ownUiVisible = visible
            instance?.let { s -> s.mainHandler.post { s.updateCamera() } }
        }

        fun start(context: Context) {
            ContextCompat.startForegroundService(context, Intent(context, GuardService::class.java))
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, GuardService::class.java))
        }

        /** Locks the phone via accessibility (preferred) or device admin. */
        fun lockPhone(context: Context): Boolean {
            if (AppLockService.lockScreen()) return true
            val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
            val admin = ComponentName(context, AdminReceiver::class.java)
            if (dpm.isAdminActive(admin)) {
                dpm.lockNow()
                return true
            }
            return false
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private val detector = FaceDetection.getClient(
        FaceDetectorOptions.Builder()
            .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
            .setMinFaceSize(0.15f)
            .build()
    )

    private var cameraProvider: ProcessCameraProvider? = null
    private var cameraBound = false
    private var screenOn = true
    @Volatile
    private var lastFaceAt = SystemClock.elapsedRealtime()
    @Volatile
    private var lastAnalyzedAt = 0L
    @Volatile
    private var multipleFacesSeen = false

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                Intent.ACTION_SCREEN_OFF -> screenOn = false
                Intent.ACTION_USER_PRESENT -> screenOn = true
            }
            updateCamera()
        }
    }

    private val checker = object : Runnable {
        override fun run() {
            if (isActive() && cameraBound) {
                val timeoutMs = Store.guardTimeoutSec(this@GuardService) * 1000L
                val idle = SystemClock.elapsedRealtime() - lastFaceAt
                if (multipleFacesSeen || idle > timeoutMs) {
                    multipleFacesSeen = false
                    lastFaceAt = SystemClock.elapsedRealtime()
                    lockPhone(this@GuardService)
                }
            }
            mainHandler.postDelayed(this, 1000)
        }
    }

    override fun onCreate() {
        super.onCreate()
        instance = this
        startInForeground()
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_USER_PRESENT)
        }
        registerReceiver(screenReceiver, filter)
        updateCamera()
        mainHandler.post(checker)
    }

    override fun onDestroy() {
        instance = null
        mainHandler.removeCallbacksAndMessages(null)
        try {
            unregisterReceiver(screenReceiver)
        } catch (_: Exception) {
        }
        cameraProvider?.unbindAll()
        cameraBound = false
        detector.close()
        executor.shutdown()
        super.onDestroy()
    }

    private fun startInForeground() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Guard mode", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val notification: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setContentTitle("Face Lock guard is on")
            .setContentText("Your phone locks when you look away.")
            .setOngoing(true)
            .setContentIntent(open)
            .build()
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
        } else {
            0
        }
        ServiceCompat.startForeground(this, NOTIFICATION_ID, notification, type)
    }

    private fun isActive() = screenOn && !ownUiVisible

    private fun updateCamera() {
        if (isActive()) startCamera() else stopCamera()
    }

    private fun startCamera() {
        if (cameraBound) return
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            if (instance == null || !isActive()) return@addListener
            try {
                val provider = future.get()
                cameraProvider = provider
                val analysis = ImageAnalysis.Builder()
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .build()
                analysis.setAnalyzer(executor) { proxy -> analyze(proxy) }
                provider.unbindAll()
                provider.bindToLifecycle(this, CameraSelector.DEFAULT_FRONT_CAMERA, analysis)
                lastFaceAt = SystemClock.elapsedRealtime()
                multipleFacesSeen = false
                cameraBound = true
            } catch (_: Exception) {
                cameraBound = false
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun stopCamera() {
        cameraProvider?.unbindAll()
        cameraBound = false
    }

    @OptIn(ExperimentalGetImage::class)
    private fun analyze(proxy: ImageProxy) {
        val now = SystemClock.elapsedRealtime()
        val media = proxy.image
        if (media == null || now - lastAnalyzedAt < ANALYZE_EVERY_MS) {
            proxy.close()
            return
        }
        lastAnalyzedAt = now
        val image = InputImage.fromMediaImage(media, proxy.imageInfo.rotationDegrees)
        detector.process(image)
            .addOnSuccessListener { faces ->
                if (faces.isNotEmpty()) lastFaceAt = SystemClock.elapsedRealtime()
                if (faces.size > 1 && Store.guardLockOnMultipleFaces(this)) {
                    multipleFacesSeen = true
                }
            }
            .addOnCompleteListener { proxy.close() }
    }
}
