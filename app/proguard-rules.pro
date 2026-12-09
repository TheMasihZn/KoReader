# proguard is used to shrink and optimize dependencies.
-dontobfuscate
-keep class org.koreader.launcher.** { *; }
-dontwarn org.tukaani.xz.LZMAInputStream

# keep kotlin.Metadata annotations
-keepattributes RuntimeVisibleAnnotations
-keep class kotlin.Metadata { *; }

# preserve the line number information for debugging stack traces.
-keepattributes SourceFile,LineNumberTable

# IntelliJ side (dev.apkintellij): WebView JavaScript bridge and archive readers
-keep class dev.apkintellij.** { *; }
-keepclassmembers class * { @android.webkit.JavascriptInterface <methods>; }
-dontwarn org.apache.commons.compress.**
-dontwarn org.brotli.**
-dontwarn com.github.luben.zstd.**
-dontwarn org.objectweb.asm.**
-dontwarn org.tukaani.xz.**
