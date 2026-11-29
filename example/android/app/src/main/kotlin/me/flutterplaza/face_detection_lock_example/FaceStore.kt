package me.flutterplaza.face_detection_lock_example

import android.content.Context
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File

/** Owner face embeddings, stored in the app's private storage. */
object FaceStore {
    private fun file(c: Context) = File(c.filesDir, "owner_face.bin")

    fun exists(c: Context) = file(c).exists()

    fun clear(c: Context) {
        file(c).delete()
    }

    fun save(c: Context, embeddings: List<FloatArray>) {
        val tmp = File(c.filesDir, "owner_face.tmp")
        DataOutputStream(tmp.outputStream().buffered()).use { out ->
            out.writeInt(embeddings.size)
            out.writeInt(embeddings.first().size)
            for (e in embeddings) for (v in e) out.writeFloat(v)
        }
        tmp.renameTo(file(c))
    }

    fun load(c: Context): List<FloatArray> {
        val f = file(c)
        if (!f.exists()) return emptyList()
        return try {
            DataInputStream(f.inputStream().buffered()).use { inp ->
                val n = inp.readInt()
                val dim = inp.readInt()
                List(n) { FloatArray(dim) { inp.readFloat() } }
            }
        } catch (_: Exception) {
            emptyList()
        }
    }
}
