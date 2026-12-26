# Keep ML Kit Barcode Scanner, CameraX, and mobile_scanner classes in release builds
-keep class dev.steenbakker.mobile_scanner.** { *; }
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_barcode.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common.** { *; }
-keep class androidx.camera.** { *; }
-dontwarn com.google.mlkit.**
-dontwarn androidx.camera.**

# Keep Firebase Messaging & flutter_local_notifications in R8 release builds
-keep class com.google.firebase.** { *; }
-keep class com.dexterous.** { *; }
-keep class com.google.gson.** { *; }
-dontwarn com.google.firebase.**
-dontwarn com.dexterous.**
