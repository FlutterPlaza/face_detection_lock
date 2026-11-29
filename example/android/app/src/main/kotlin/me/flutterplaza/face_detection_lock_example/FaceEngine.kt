package me.flutterplaza.face_detection_lock_example

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Matrix
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.Face
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions
import java.io.ByteArrayOutputStream
import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.Executors
import kotlin.math.max

/** What the engine saw in one camera frame. */
data class FrameResult(
    /** Number of faces in view. */
    val faces: Int,
    /** Best similarity (0..1) between any face in view and the owner. */
    val bestSimilarity: Float,
    /** The registered owner is in view. */
    val ownerPresent: Boolean,
    /** At least one face in view is NOT the owner. */
    val strangerPresent: Boolean,
    /** Small mirrored JPEG of the frame, only when a listener wants it. */
    val preview: ByteArray?,
    val enrollProgress: Int = -1,
    val enrollTotal: Int = 0,
    val error: String? = null,
)

/**
 * Shared camera + face recognition engine used by Guard mode, the app lock
 * screen and enrollment. Only one camera session runs at a time; every
 * listener receives every result.
 *
 * Pipeline: CameraX frame -> ML Kit face detection -> crop each face ->
 * FaceNet (TFLite) embedding -> cosine similarity against the owner's
 * enrolled embeddings.
 */
object FaceEngine : LifecycleOwner {

    interface Listener {
        fun onFrame(result: FrameResult)
        val wantsPreview: Boolean get() = false
    }

    private const val FRAME_INTERVAL_MS = 350L
    const val ENROLL_SAMPLES = 15
    private const val ENROLL_SPACING_MS = 300L

    private val main = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private val listeners = CopyOnWriteArraySet<Listener>()
    private val registry by lazy { LifecycleRegistry(this) }
    override val lifecycle: Lifecycle get() = registry

    private lateinit var appContext: Context
    private var recognizer: FaceRecognizer? = null
    private val detector by lazy {
        FaceDetection.getClient(
            FaceDetectorOptions.Builder()
                .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST)
                .setMinFaceSize(0.12f)
                .build()
        )
    }

    private var provider: ProcessCameraProvider? = null
    private var running = false
    @Volatile private var lastFrameAt = 0L

    // Owner templates, cached in memory.
    @Volatile private var owner: List<FloatArray>? = null

    // Enrollment session (accessed on the analyzer thread).
    @Volatile private var enrolling = false
    private val enrollSamples = mutableListOf<FloatArray>()
    private var lastEnrollAt = 0L
    private var enrollDone: ((Boolean, String?) -> Unit)? = null

    fun init(context: Context) {
        if (!::appContext.isInitialized) appContext = context.applicationContext
    }

    // ---- owner templates ---------------------------------------------------

    fun hasOwner(context: Context): Boolean {
        init(context)
        return FaceStore.exists(appContext)
    }

    fun clearOwner(context: Context) {
        init(context)
        FaceStore.clear(appContext)
        owner = null
    }

    private fun ownerTemplates(): List<FloatArray> =
        owner ?: FaceStore.load(appContext).also { owner = it }

    // ---- listeners / camera --------------------------------------------------

    fun addListener(context: Context, l: Listener) {
        init(context)
        listeners.add(l)
        main.post { updateCamera() }
    }

    fun removeListener(l: Listener) {
        listeners.remove(l)
        main.post { updateCamera() }
    }

    /** Starts collecting [ENROLL_SAMPLES] embeddings of a single face. */
    fun startEnroll(onDone: (Boolean, String?) -> Unit) {
        executor.execute {
            enrollSamples.clear()
            lastEnrollAt = 0L
            enrollDone = onDone
            enrolling = true
        }
    }

    fun cancelEnroll() {
        executor.execute {
            enrolling = false
            enrollDone = null
            enrollSamples.clear()
        }
    }

    private fun updateCamera() {
        if (listeners.isEmpty()) stopCamera() else startCamera()
    }

    private fun startCamera() {
        if (running) return
        if (ContextCompat.checkSelfPermission(appContext, Manifest.permission.CAMERA) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            broadcast(FrameResult(0, 0f, false, false, null, error = "Camera permission not granted"))
            return
        }
        running = true
        if (registry.currentState == Lifecycle.State.INITIALIZED) {
            registry.currentState = Lifecycle.State.CREATED
        }
        val future = ProcessCameraProvider.getInstance(appContext)
        future.addListener({
            if (!running) return@addListener
            try {
                val p = future.get()
                provider = p
                val analysis = ImageAnalysis.Builder()
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                    .build()
                analysis.setAnalyzer(executor) { proxy -> analyze(proxy) }
                p.unbindAll()
                val camera = p.bindToLifecycle(this, CameraSelector.DEFAULT_FRONT_CAMERA, analysis)
                registry.currentState = Lifecycle.State.RESUMED
                // Report camera failures (in use by another app, disabled...).
                camera.cameraInfo.cameraState.observe(this) { state ->
                    val err = state.error ?: return@observe
                    broadcast(
                        FrameResult(0, 0f, false, false, null, error = "Camera error ${err.code}")
                    )
                }
            } catch (e: Exception) {
                running = false
                broadcast(FrameResult(0, 0f, false, false, null, error = "Camera: ${e.message}"))
            }
        }, ContextCompat.getMainExecutor(appContext))
    }

    private fun stopCamera() {
        if (!running) return
        running = false
        provider?.unbindAll()
        if (registry.currentState.isAtLeast(Lifecycle.State.CREATED)) {
            registry.currentState = Lifecycle.State.CREATED
        }
    }

    private fun broadcast(r: FrameResult) {
        for (l in listeners) {
            try {
                l.onFrame(r)
            } catch (_: Exception) {
            }
        }
    }

    // ---- frame analysis (executor thread) ----------------------------------

    private fun analyze(proxy: ImageProxy) {
        val now = SystemClock.elapsedRealtime()
        if (now - lastFrameAt < FRAME_INTERVAL_MS) {
            proxy.close()
            return
        }
        lastFrameAt = now
        val frame: Bitmap
        try {
            frame = rotate(proxy.toBitmap(), proxy.imageInfo.rotationDegrees)
        } catch (e: Exception) {
            broadcast(FrameResult(0, 0f, false, false, null, error = "Frame: ${e.message}"))
            return
        } finally {
            proxy.close()
        }

        try {
            val rec = recognizer ?: FaceRecognizer(appContext).also { recognizer = it }
            val faces = Tasks.await(detector.process(InputImage.fromBitmap(frame, 0)))
                .sortedByDescending { it.boundingBox.width() * it.boundingBox.height() }
                .take(3)
            val templates = ownerTemplates()
            val threshold = Store.matchThreshold(appContext)

            var best = 0f
            var stranger = false
            val embeddings = faces.map { face ->
                val e = rec.embed(cropFace(frame, face))
                val sim = if (templates.isEmpty()) 0f else templates.maxOf { cosine(it, e) }
                best = max(best, sim)
                if (sim < threshold) stranger = true
                e
            }

            var progress = -1
            if (enrolling) {
                if (faces.size == 1 && now - lastEnrollAt >= ENROLL_SPACING_MS) {
                    enrollSamples.add(embeddings[0])
                    lastEnrollAt = now
                }
                progress = enrollSamples.size
                if (enrollSamples.size >= ENROLL_SAMPLES) finishEnroll()
            }

            val wantsPreview = listeners.any { it.wantsPreview }
            broadcast(
                FrameResult(
                    faces = faces.size,
                    bestSimilarity = best,
                    ownerPresent = templates.isNotEmpty() && best >= threshold,
                    strangerPresent = templates.isNotEmpty() && stranger,
                    preview = if (wantsPreview) preview(frame) else null,
                    enrollProgress = progress,
                    enrollTotal = ENROLL_SAMPLES,
                )
            )
        } catch (e: Exception) {
            broadcast(FrameResult(0, 0f, false, false, null, error = e.toString()))
        }
    }

    private fun finishEnroll() {
        enrolling = false
        val done = enrollDone
        enrollDone = null
        try {
            val samples = enrollSamples.toList()
            FaceStore.save(appContext, samples)
            owner = samples
            main.post { done?.invoke(true, null) }
        } catch (e: Exception) {
            main.post { done?.invoke(false, e.toString()) }
        }
        enrollSamples.clear()
    }

    private fun rotate(b: Bitmap, degrees: Int): Bitmap {
        if (degrees == 0) return b
        val m = Matrix().apply { postRotate(degrees.toFloat()) }
        return Bitmap.createBitmap(b, 0, 0, b.width, b.height, m, true)
    }

    /** Square crop around the face, slightly enlarged, upright. */
    private fun cropFace(frame: Bitmap, face: Face): Bitmap {
        val box: Rect = face.boundingBox
        val cx = box.exactCenterX()
        val cy = box.exactCenterY()
        val size = max(box.width(), box.height()) * 1.15f
        val left = (cx - size / 2).toInt().coerceIn(0, frame.width - 1)
        val top = (cy - size / 2).toInt().coerceIn(0, frame.height - 1)
        val w = size.toInt().coerceAtMost(frame.width - left).coerceAtLeast(1)
        val h = size.toInt().coerceAtMost(frame.height - top).coerceAtLeast(1)
        val m = Matrix()
        val tilt = face.headEulerAngleZ
        if (kotlin.math.abs(tilt) > 5f) m.postRotate(tilt, w / 2f, h / 2f)
        return Bitmap.createBitmap(frame, left, top, w, h, m, true)
    }

    private fun preview(frame: Bitmap): ByteArray {
        val scale = 240f / max(frame.width, frame.height)
        val m = Matrix().apply {
            postScale(-scale, scale) // mirror like a selfie camera
        }
        val small = Bitmap.createBitmap(frame, 0, 0, frame.width, frame.height, m, true)
        val out = ByteArrayOutputStream()
        small.compress(Bitmap.CompressFormat.JPEG, 60, out)
        return out.toByteArray()
    }

    private fun cosine(a: FloatArray, b: FloatArray): Float {
        var dot = 0f
        for (i in a.indices) dot += a[i] * b[i]
        return dot // both are L2-normalised
    }
}
