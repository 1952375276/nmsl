/// 导出参数模型（对应需求文档 2.6 节、F-11）
library;

enum ExportFormat { mp3, m4a }

enum ExportBitrate {
  kbps128(128),
  kbps192(192);

  final int value;
  const ExportBitrate(this.value);
}

class ExportConfig {
  final ExportFormat format;
  final ExportBitrate bitrate;
  /// 不含扩展名，导出前须清洗非法路径字符
  final String outputFileName;
  /// 默认 20ms 防爆音淡入淡出
  final int fadeDurationMs;

  const ExportConfig({
    required this.format,
    required this.bitrate,
    required this.outputFileName,
    this.fadeDurationMs = 20,
  });

  String get extension => format == ExportFormat.mp3 ? 'mp3' : 'm4a';
}
