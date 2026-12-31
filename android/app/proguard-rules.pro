# FFmpeg Kit（ffmpeg_kit_flutter_new_audio / com.antonkarpenko.ffmpegkit）JNI 回调与原生类
# 对应需求文档 4.1：开启 minifyEnabled=true 后必须保留，否则 Debug 正常但 Release 导出崩溃
-keep class com.antonkarpenko.ffmpegkit.** { *; }
-keep class com.antonkarpenko.ffmpegkit_flutter.NewFFmpegKitFlutterPlugin { *; }
-keep class io.flutter.plugins.** { *; }
