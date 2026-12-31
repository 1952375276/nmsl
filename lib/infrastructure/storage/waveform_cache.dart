/// 波形峰值多级缓存：按源文件路径 + 大小 + 修改时间生成键，缓存高分辨率峰值；
/// 再次加载同一音频（任意 barCount）直接读取缓存并降采样，避免重复 FFmpeg 解码。
library;

import 'dart:convert';
import 'dart:io';

import '../../core/utils/file_cache_manager.dart';
import '../../core/utils/stable_hash.dart';
import '../../core/utils/waveform_peaks.dart';

class WaveformCache {
  WaveformCache({Future<Directory> Function()? baseDirProvider})
      : _baseDirProvider =
            baseDirProvider ?? (() => FileCacheManager.workDir);

  final Future<Directory> Function() _baseDirProvider;

  Future<Directory> _cacheDir() async {
    final base = await _baseDirProvider();
    final dir = Directory('${base.path}/waveform_cache');
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  Future<File?> _fileFor(String filePath) async {
    try {
      final stat = await File(filePath).stat();
      final key = stableHashHex(
        '$filePath|${stat.size}|${stat.modified.millisecondsSinceEpoch}',
      );
      final dir = await _cacheDir();
      return File('${dir.path}/$key.json');
    } catch (_) {
      return null;
    }
  }

  /// 读取缓存峰值并按 [barCount] 降采样；缓存不存在或损坏返回 null
  Future<List<double>?> load(String filePath, {required int barCount}) async {
    try {
      final file = await _fileFor(filePath);
      if (file == null || !file.existsSync()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      final rawPeaks = decoded['peaks'];
      if (rawPeaks is! List) return null;
      final peaks = <double>[];
      for (final item in rawPeaks) {
        if (item is num) peaks.add(item.toDouble().clamp(0.0, 1.0));
      }
      if (peaks.isEmpty) return null;
      return downsamplePeaks(peaks, barCount);
    } catch (_) {
      return null;
    }
  }

  /// 写入高分辨率峰值（保留 4 位小数压缩体积）
  Future<void> save(String filePath, List<double> peaks) async {
    try {
      final file = await _fileFor(filePath);
      if (file == null) return;
      final payload = {
        'version': 1,
        'barCount': peaks.length,
        'peaks': peaks
            .map((p) => double.parse(p.clamp(0.0, 1.0).toStringAsFixed(4)))
            .toList(),
      };
      await file.writeAsString(jsonEncode(payload));
    } catch (_) {
      // 缓存写入失败不影响波形使用
    }
  }

  Future<void> clear() async {
    try {
      final dir = await _cacheDir();
      if (dir.existsSync()) await dir.delete(recursive: true);
    } catch (_) {
      // 忽略清理失败
    }
  }
}
