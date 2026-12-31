/// 智能导出文件名建议（纯 Dart，便于单测）
///
/// 规则：
/// - 单源单段：`源文件名_YYYYMMDD`
/// - 单源多段 / 多源：`首段源文件名_拼接_YYYYMMDD`
/// - 若当天已有同名导出，追加 `_v2`、`_v3` 避免覆盖
/// - 最终经 [FileCacheManager.sanitizeOutputName] 清洗非法字符并限制长度
library;

import 'package:audioclipper/core/utils/file_cache_manager.dart';
import 'package:audioclipper/domain/models/audio_clip.dart';
import 'package:audioclipper/domain/models/audio_source.dart';

String suggestExportName(
  List<AudioClip> clips,
  Map<String, AudioSource> sources, {
  DateTime? now,
  int existingSameDayCount = 0,
}) {
  if (clips.isEmpty) return '音频剪辑';
  final nowDate = now ?? DateTime.now();
  final date = '${nowDate.year}'
      '${nowDate.month.toString().padLeft(2, '0')}'
      '${nowDate.day.toString().padLeft(2, '0')}';

  final distinctSources = <String>{
    for (final clip in clips) clip.sourceId,
  };
  final firstSource = sources[clips.first.sourceId];
  var base = firstSource?.originalName ?? '';
  final dot = base.lastIndexOf('.');
  if (dot > 0) base = base.substring(0, dot);
  base = FileCacheManager.sanitizeOutputName(base);
  if (base.isEmpty) base = '音频剪辑';
  if (base.length > 40) base = base.substring(0, 40);

  final multiSegment = clips.length > 1 || distinctSources.length > 1;
  final stem = multiSegment ? '${base}_拼接_$date' : '${base}_$date';
  final suffix = existingSameDayCount > 0 ? '_v${existingSameDayCount + 1}' : '';
  return FileCacheManager.sanitizeOutputName('$stem$suffix');
}
