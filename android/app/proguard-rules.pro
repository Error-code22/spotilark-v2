# ── QuickJS (org.mozilla.javascript) ─────────────────────────────────────────
# QuickJS is only used on desktop (yt-dlp JS challenges). On Android, NewPipe
# handles extraction instead, but QuickJS code still compiles into the APK.
# Suppress warnings about JDK-only references (jdk.dynalink, java.beans).
-dontwarn org.mozilla.javascript.**
-dontwarn jdk.dynalink.**
-dontwarn java.beans.**

# Keep org.mozilla.javascript classes referenced reflectively by QuickJS.
-keep class org.mozilla.javascript.** { *; }

# Keep java.beans for QuickJS runtime (desktop only, but kept for safety).
-keep class java.beans.** { *; }

# ── media_kit / libmpv ───────────────────────────────────────────────────────
-keep class org.videolan.** { *; }

# ── audio_service plugin ─────────────────────────────────────────────────────
-keep class com.baseflow.audio.** { *; }

# ── Keep native method names (JNI) ───────────────────────────────────────────
-keepclasseswithmembernames class * {
    native <methods>;
}

# ── Keep enum values accessed via reflection ─────────────────────────────────
-keepclassmembers enum * {
    public static **[] values();
    public static ** valueOf(java.lang.String);
}
