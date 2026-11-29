package me.flutterplaza.face_detection_lock_example

import android.content.Context
import android.graphics.Bitmap
import org.tensorflow.lite.Interpreter
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.sqrt

/**
 * FaceNet face embedding model (TFLite, 160x160 RGB in, 128 floats out).
 * Two photos of the same person give embeddings with high cosine
 * similarity; different people give low similarity.
 */
class FaceRecognizer(context: Context) {
    private val interpreter: Interpreter
    private val inputSize: Int
    private val embeddingSize: Int

    init {
        val bytes = context.assets.open("facenet.tflite").use { it.readBytes() }
        val model = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
        model.put(bytes).rewind()
        interpreter = Interpreter(model, Interpreter.Options().setNumThreads(2))
        inputSize = interpreter.getInputTensor(0).shape()[1]
        embeddingSize = interpreter.getOutputTensor(0).shape()[1]
    }

    /** Returns an L2-normalised embedding for a face crop. */
    fun embed(face: Bitmap): FloatArray {
        val scaled = Bitmap.createScaledBitmap(face, inputSize, inputSize, true)
        val pixels = IntArray(inputSize * inputSize)
        scaled.getPixels(pixels, 0, inputSize, 0, 0, inputSize, inputSize)
        val input = ByteBuffer.allocateDirect(4 * pixels.size * 3).order(ByteOrder.nativeOrder())
        for (p in pixels) {
            input.putFloat((((p shr 16) and 0xFF) - 127.5f) / 128f)
            input.putFloat((((p shr 8) and 0xFF) - 127.5f) / 128f)
            input.putFloat(((p and 0xFF) - 127.5f) / 128f)
        }
        input.rewind()
        val output = Array(1) { FloatArray(embeddingSize) }
        interpreter.run(input, output)
        val e = output[0]
        var norm = 0f
        for (v in e) norm += v * v
        norm = sqrt(norm).coerceAtLeast(1e-6f)
        for (i in e.indices) e[i] /= norm
        return e
    }
}
