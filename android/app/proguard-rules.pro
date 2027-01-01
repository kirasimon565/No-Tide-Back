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

# Room / WorkManager reflective instantiation (release-only launch crash):
# AGP 9's R8 strict full mode keeps the class from Room 2.5's bare consumer
# rule `-keep class * extends androidx.room.RoomDatabase` but strips the
# no-arg constructor, so Room's reflective `WorkDatabase_Impl` creation throws
# inside androidx.startup's WorkManagerInitializer before any app code runs.
# Name the constructors explicitly (the long-term fix once the gradle.properties
# compatibility flag below is removed by a future AGP).
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class * extends androidx.work.InputMerger { <init>(); }
