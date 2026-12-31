/// 音频源模型（对应需求文档 2.6 节）
/// 纯 Dart、零平台依赖，便于单元测试与 JSON 本地持久化。
class AudioSource {
  final String id;

  /// 用户看到的原始文件名（可含中文、空格、特殊字符）
  final String originalName;

  /// 应用安全缓存目录的纯 ASCII 规范路径（防路径转义坑）
  final String cachedPath;

  /// 精确总时长（毫秒）
  final int durationMs;
  final int sampleRate;
  final int channels;

  /// 归一化波形振幅数组 [0.0 .. 1.0]
  final List<double> peaks;

  const AudioSource({
    required this.id,
    required this.originalName,
    required this.cachedPath,
    required this.durationMs,
    required this.sampleRate,
    required this.channels,
    required this.peaks,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'originalName': originalName,
        'cachedPath': cachedPath,
        'durationMs': durationMs,
        'sampleRate': sampleRate,
        'channels': channels,
        'peaks': peaks.map((p) => double.parse(p.toStringAsFixed(4))).toList(),
      };

  /// 宽松解析：字段缺失或类型非法时返回 null（由调用方跳过该条记录）
  static AudioSource? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final originalName = raw['originalName'];
    final cachedPath = raw['cachedPath'];
    final durationMs = raw['durationMs'];
    final sampleRate = raw['sampleRate'];
    final channels = raw['channels'];
    final peaksRaw = raw['peaks'];
    if (id is! String ||
        originalName is! String ||
        cachedPath is! String ||
        durationMs is! num ||
        sampleRate is! num ||
        channels is! num ||
        peaksRaw is! List) {
      return null;
    }
    final peaks = <double>[];
    for (final p in peaksRaw) {
      if (p is num) peaks.add(p.toDouble());
    }
    return AudioSource(
      id: id,
      originalName: originalName,
      cachedPath: cachedPath,
      durationMs: durationMs.toInt(),
      sampleRate: sampleRate.toInt(),
      channels: channels.toInt(),
      peaks: peaks,
    );
  }
}
