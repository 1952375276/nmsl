/// 毫秒 <-> mm:ss.S 时间格式化工具（对应需求文档 2.2 节、F-04）
library;

/// 将毫秒格式化为 mm:ss.S（保留 1 位小数，如 01:05.3）
String formatMillis(int milliseconds) {
  final clamped = milliseconds < 0 ? 0 : milliseconds;
  final totalTenths = clamped ~/ 100;
  final tenths = totalTenths % 10;
  final totalSeconds = totalTenths ~/ 10;
  final seconds = totalSeconds % 60;
  final minutes = totalSeconds ~/ 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return '$mm:$ss.$tenths';
}

/// 将毫秒格式化为秒字符串（用于 FFmpeg -ss / -to 参数，如 12.500）
String formatSeconds(double seconds) => seconds.toStringAsFixed(3);

/// 毫秒转秒
double millisToSeconds(int milliseconds) => milliseconds / 1000.0;

/// 秒转毫秒
int secondsToMillis(double seconds) => (seconds * 1000).round();
