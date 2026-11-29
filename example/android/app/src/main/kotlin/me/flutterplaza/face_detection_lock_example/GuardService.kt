package me.flutterplaza.face_detection_lock_example

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.app.admin.DevicePolicyManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/**
 * Guard mode: while the phone is unlocked, the front camera checks that the
 * registered owner is the one using it. The phone locks when:
 *  - the owner's face has been out of view for the chosen number of seconds,
 *  - a stranger is looking at the screen without the owner, or
 *  - (optional) a stranger is looking at the screen together with the owner.
 */
class GuardService : Service(), FaceEngine.Listener {

    companion object {
        private const val CHANNEL_ID = "guard"
        private const val NOTIFICATION_ID = 42

        /** A stranger must be seen this long (without the owner) to lock. */
        private const val STRANGER_GRACE_MS = 1200L

        @Volatile
        var instance: GuardService? = null
            private set

        val isRunning get() = instance != null

        /** No locking while our own screens are open. */
        @Volatile
        private var ownUiVisible = false

        fun setOwnUiVisible(visible: Boolean) {
            ownUiVisible = visible
            instance?.resetTimers()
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

    private val main = Handler(Looper.getMainLooper())
    private var screenOn = true
    private var listening = false
    @Volatile private var lastOwnerAt = SystemClock.elapsedRealtime()
    @Volatile private var strangerSince = 0L

    private val screenReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                Intent.ACTION_SCREEN_OFF -> screenOn = false
                Intent.ACTION_USER_PRESENT -> screenOn = true
            }
            resetTimers()
            updateListening()
        }
    }

    private val checker = object : Runnable {
        override fun run() {
            if (listening && !ownUiVisible) {
                val timeoutMs = Store.guardTimeoutSec(this@GuardService) * 1000L
                if (SystemClock.elapsedRealtime() - lastOwnerAt > timeoutMs) lock()
            }
            main.postDelayed(this, 500)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        startInForeground()
        registerReceiver(screenReceiver, IntentFilter().apply {
            addAction(Intent.ACTION_SCREEN_OFF)
            addAction(Intent.ACTION_USER_PRESENT)
        })
        updateListening()
        main.post(checker)
    }

    override fun onDestroy() {
        instance = null
        main.removeCallbacksAndMessages(null)
        try {
            unregisterReceiver(screenReceiver)
        } catch (_: Exception) {
        }
        FaceEngine.removeListener(this)
        super.onDestroy()
    }

    private fun updateListening() {
        val shouldListen = screenOn
        if (shouldListen == listening) return
        listening = shouldListen
        if (shouldListen) FaceEngine.addListener(this, this) else FaceEngine.removeListener(this)
        resetTimers()
    }

    fun resetTimers() {
        lastOwnerAt = SystemClock.elapsedRealtime()
        strangerSince = 0L
    }

    override fun onFrame(result: FrameResult) {
        if (result.error != null) return
        val now = SystemClock.elapsedRealtime()
        if (result.ownerPresent) lastOwnerAt = now

        val strangerAlone = result.strangerPresent && !result.ownerPresent
        val strangerWithOwner = result.strangerPresent && result.ownerPresent &&
            Store.guardLockOnMultipleFaces(this)
        if (strangerAlone || strangerWithOwner) {
            if (strangerSince == 0L) strangerSince = now
            if (now - strangerSince >= STRANGER_GRACE_MS) main.post { lock() }
        } else {
            strangerSince = 0L
        }
    }

    private fun lock() {
        if (!listening || ownUiVisible) return
        resetTimers()
        lockPhone(this)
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
            .setContentText("The phone locks when your face is not in view.")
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
}
