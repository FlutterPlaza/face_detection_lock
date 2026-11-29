# Keep ML Kit and the Flutter ML Kit plugins intact in release builds.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_face** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common** { *; }
-keep class com.google_mlkit_commons.** { *; }
-keep class com.google_mlkit_face_detection.** { *; }
-dontwarn com.google.mlkit.**
-keep class org.tensorflow.lite.** { *; }
-dontwarn org.tensorflow.lite.**
