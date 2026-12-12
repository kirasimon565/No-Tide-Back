# Firebase / Firestore model classes are accessed reflectively.
-keep class com.google.firebase.** { *; }
-keepattributes Signature
-keepattributes *Annotation*

# Google Sign-In
-keep class com.google.android.gms.auth.** { *; }

# Flutter
-keep class io.flutter.** { *; }

# Flutter deferred components reference Play Core classes that may be absent
# from the runtime classpath in non-Play builds (Amazon / Samsung).
-dontwarn com.google.android.play.core.**
-keep class com.google.android.play.core.** { *; }

# Crashlytics: without these R8 strips the metadata the report needs and the
# stack traces arrive symbol-less, which makes the telemetry useless.
-keepattributes SourceFile,LineNumberTable
-keep public class * extends java.lang.Exception
-keep class com.google.firebase.crashlytics.** { *; }
-dontwarn com.google.firebase.crashlytics.**
