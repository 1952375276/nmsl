/// FFmpeg 音频引擎实现（对应需求文档 2.4 / 2.5 节，M0 已选定 LGPL audio 变体）
///
/// 依赖：`ffmpeg_kit_flutter_new_audio: ^4.0.2`（LGPL 3.0、不含 GPL 组件、含 libmp3lame）。
/// 命令模板遵循文档 2.5 节：
/// 1) FFprobe JSON 探测：校验 audio 流、时长、采样率与声道
/// 2) 流式抽稀：解码为 1000Hz 单声道 s16le PCM，Isolate 分桶求峰值后删除临时文件
/// 3) 多段裁剪 / 归一化 / 音量 / 淡入淡出 / 拼接导出（主轨道整体试听复用同一命令）
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/return_code.dart';

import '../../core/constants/audio_constants.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/audio_filters.dart';
import '../../core/utils/file_cache_manager.dart';
import '../../core/utils/waveform_peaks.dart';
import '../../domain/models/audio_clip.dart';
import '../../domain/models/audio_source.dart';
import '../../domain/models/export_config.dart';
import '../../domain/repositories/audio_engine.dart';
import '../storage/waveform_cache.dart';

class FfmpegAudioEngine implements AudioEngine {
  FfmpegAudioEngine({WaveformCache? waveformCache})
      : _waveformCache = waveformCache ?? WaveformCache();

  final WaveformCache _waveformCache;

  /// 当前正在执行的 FFmpeg 会话 ID，供 cancel() 终止
  int? _activeSessionId;
  bool _cancelled = false;

  @override
  Future<AudioProbeResult> probe(String filePath) async {
    // 使用参数数组而非拼接命令字符串，彻底规避中文/空格/引号路径解析问题
    final session = await FFprobeKit.executeWithArguments([
      '-v',
      'error',
      '-print_format',
      'json',
      '-show_format',
      '-show_streams',
      filePath,
    ]);
    final returnCode = await session.getReturnCode();
    if (!ReturnCode.isSuccess(returnCode)) {
      final logs = await session.getLogsAsString();
      throw AudioEngineException('无法读取音频信息，文件可能已损坏或格式不支持：$logs');
    }

    final output = await session.getOutput();
    if (output == null || output.trim().isEmpty) {
      throw const UnsupportedAudioException('未读取到有效音频信息');
    }

    Map<String, dynamic> json;
    try {
      json = jsonDecode(output) as Map<String, dynamic>;
    } on FormatException {
      throw const UnsupportedAudioException('音频信息解析失败，文件可能已损坏');
    }

    final streams = json['streams'] as List<dynamic>? ?? const [];
    final audioStream = streams.whereType<Map<String, dynamic>>().firstWhere(
          (stream) => stream['codec_type'] == 'audio',
          orElse: () => throw const UnsupportedAudioException('文件中没有音频流'),
        );
    final format = json['format'] as Map<String, dynamic>? ?? const {};

    final durationSeconds = double.tryParse(
          (format['duration'] ?? audioStream['duration'] ?? '0').toString(),
        ) ??
        0.0;
    final durationMs = (durationSeconds * 1000).round();
    if (durationMs < kMinImportDurationMs || durationMs > kMaxImportDurationMs) {
      throw InvalidDurationException(
        '音频时长需在 0.5 秒至 2 小时之间（当前 ${(durationMs / 1000).toStringAsFixed(1)} 秒）',
      );
    }

    final sampleRate = int.tryParse(audioStream['sample_rate']?.toString() ?? '') ?? 0;
    final channels = int.tryParse(audioStream['channels']?.toString() ?? '') ?? 0;
    final codecName = audioStream['codec_name']?.toString() ?? 'unknown';

    if (sampleRate <= 0 || channels <= 0) {
      throw const UnsupportedAudioException('音频采样率或声道信息无效');
    }

    return AudioProbeResult(
      durationMs: durationMs,
      sampleRate: sampleRate,
      channels: channels,
      codecName: codecName,
    );
  }

  @override
  Future<List<double>> extractWaveform(
    String filePath, {
    int barCount = kWaveformBarCount,
    void Function(double)? onProgress,
    int? durationMs,
  }) async {
    // 1) 多级波形缓存命中：直接降采样返回，跳过 FFmpeg 解码
    final cached = await _waveformCache.load(filePath, barCount: barCount);
    if (cached != null && cached.length == barCount) {
      onProgress?.call(1.0);
      return cached;
    }

    onProgress?.call(0.05);
    final totalMs = durationMs ?? 0;
    final List<double> peaks;
    if (totalMs >= kWaveformChunkThresholdMs && totalMs > 0) {
      peaks = await _extractChunkedWaveform(
        filePath,
        barCount: barCount,
        durationMs: totalMs,
        onProgress: onProgress,
      );
    } else {
      peaks = await _extractWholeWaveform(
        filePath,
        barCount: barCount,
        onProgress: onProgress,
      );
    }
    await _waveformCache.save(filePath, peaks);
    onProgress?.call(1.0);
    return peaks;
  }

  /// 短音频单次解码全量波形
  Future<List<double>> _extractWholeWaveform(
    String filePath, {
    required int barCount,
    void Function(double)? onProgress,
  }) async {
    final workDir = await FileCacheManager.workDir;
    final pcmPath =
        '${workDir.path}/wave_${DateTime.now().microsecondsSinceEpoch}.pcm';

    try {
      // Step 1: 极速解码为 1000Hz 单声道 16-bit 小端 PCM（文档 2.5 节 2）
      final session = await FFmpegKit.executeWithArguments([
        '-y',
        '-i',
        filePath,
        '-ac',
        '1',
        '-ar',
        '$kWaveformPcmSampleRate',
        '-f',
        's16le',
        pcmPath,
      ]);
      _activeSessionId = session.getSessionId();
      final returnCode = await session.getReturnCode();
      if (!ReturnCode.isSuccess(returnCode)) {
        final logs = await session.getLogsAsString();
        throw AudioEngineException('波形提取失败：$logs');
      }

      onProgress?.call(0.75);
      // Step 2: 在后台 Isolate 中分桶计算振幅包络，避免阻塞 UI（文档 2.7 避坑规范 2）
      return await Isolate.run(
        () => computeWaveformPeaksFromFile(pcmPath, barCount),
      );
    } finally {
      _activeSessionId = null;
      // Step 3: 立即删除临时 PCM，仅保留内存中的 peaks
      await FileCacheManager.deleteIfExists(pcmPath);
    }
  }

  /// 长音频按时间窗口分段解码（默认每段 5 分钟），逐段抽稀后合并为全局峰值，
  /// 避免一次性解码整轨造成的耗时卡顿与临时 PCM 内存峰值。
  Future<List<double>> _extractChunkedWaveform(
    String filePath, {
    required int barCount,
    required int durationMs,
    void Function(double)? onProgress,
  }) async {
    final workDir = await FileCacheManager.workDir;
    final segments = <({int startMs, int endMs, List<double> peaks})>[];
    final chunkCount =
        (durationMs / kWaveformChunkWindowMs).ceil().clamp(1, 1000);
    final chunkProgressSpan = 0.9 / chunkCount;

    for (var i = 0; i < chunkCount; i++) {
      final startMs = i * kWaveformChunkWindowMs;
      final endMs = math.min(durationMs, startMs + kWaveformChunkWindowMs);
      final lengthMs = endMs - startMs;
      if (lengthMs <= 0) break;
      final pcmPath =
          '${workDir.path}/wave_chunk_${i}_${DateTime.now().microsecondsSinceEpoch}.pcm';
      try {
        final session = await FFmpegKit.executeWithArguments([
          '-y',
          '-ss',
          _seconds(startMs),
          '-t',
          _seconds(lengthMs),
          '-i',
          filePath,
          '-ac',
          '1',
          '-ar',
          '$kWaveformPcmSampleRate',
          '-f',
          's16le',
          pcmPath,
        ]);
        _activeSessionId = session.getSessionId();
        final returnCode = await session.getReturnCode();
        if (!ReturnCode.isSuccess(returnCode)) {
          final logs = await session.getLogsAsString();
          throw AudioEngineException('波形提取失败：$logs');
        }
        final localBars = math.max(
          4,
          (barCount * lengthMs / durationMs).round(),
        );
        final chunkPeaks = await Isolate.run(
          () => computeWaveformPeaksFromFile(pcmPath, localBars),
        );
        segments.add((startMs: startMs, endMs: endMs, peaks: chunkPeaks));
        onProgress?.call(0.05 + chunkProgressSpan * (i + 1));
      } finally {
        _activeSessionId = null;
        await FileCacheManager.deleteIfExists(pcmPath);
      }
    }
    return mergeSegmentPeaks(segments, durationMs, barCount);
  }

  @override
  Future<String> export({
    required List<AudioClip> clips,
    required List<AudioSource> sources,
    required ExportConfig config,
    required String outputPath,
    ExportProgressCallback? onProgress,
  }) async {
    _cancelled = false;
    if (clips.isEmpty) {
      throw const InvalidClipException('主轨道还没有片段，请先加入片段');
    }
    if (clips.length > kMaxSpliceClips) {
      throw InvalidClipException('主轨道最多支持 $kMaxSpliceClips 段');
    }

    final sourceMap = {for (final s in sources) s.id: s};
    final args = <String>['-y'];
    final filters = <String>[];

    for (var i = 0; i < clips.length; i++) {
      final clip = clips[i];
      final source = sourceMap[clip.sourceId];
      if (source == null) {
        throw const InvalidClipException('源文件已失效，请重新导入后再试');
      }
      if (!File(source.cachedPath).existsSync()) {
        throw AudioEngineException('源文件不存在：${source.originalName}');
      }
      if (clip.startMs < 0 ||
          clip.endMs > source.durationMs ||
          clip.sourceDurationMs < kMinClipDurationMs) {
        throw const InvalidClipException('片段裁剪区间不合法，请重新调整');
      }

      // -ss/-to 放在 -i 之前作为输入选项，按绝对毫秒定位源音频
      args.addAll([
        '-ss',
        _seconds(clip.startMs),
        '-to',
        _seconds(clip.endMs),
        '-i',
        source.cachedPath,
      ]);

      // 统一滤镜链：音量、人声清理、变调（补偿）、变速、淡入淡出（见 audio_filters.dart）
      final chain = buildClipFilters(
        clip,
        sampleRate: kNormalizedSampleRate,
      );
      filters.add('[$i:a]${chain.join(',')}[a$i]');
    }

    if (clips.length > 1) {
      filters.add(
        '${List.generate(clips.length, (i) => '[a$i]').join()}'
        'concat=n=${clips.length}:v=0:a=1[out]',
      );
    } else {
      filters.add('[a0]anull[out]');
    }

    final totalExpectedDurationMs =
        clips.fold<int>(0, (sum, clip) => sum + clip.durationMs);
    final outputFile = File(outputPath);
    await outputFile.parent.create(recursive: true);
    await FileCacheManager.deleteIfExists(outputPath);

    args.addAll([
      '-filter_complex',
      filters.join(';'),
      '-map',
      '[out]',
      '-c:a',
      config.format == ExportFormat.mp3 ? 'libmp3lame' : 'aac',
      '-b:a',
      '${config.bitrate.value}k',
      '-ar',
      '$kNormalizedSampleRate',
      '-ac',
      '$kNormalizedChannels',
    ]);
    if (config.format == ExportFormat.m4a) {
      args.addAll(['-movflags', '+faststart']);
    }
    args.add(outputPath);

    final completer = Completer<ReturnCode?>();
    final session = await FFmpegKit.executeWithArgumentsAsync(
      args,
      (finished) {
        if (!completer.isCompleted) completer.complete(finished.getReturnCode());
      },
      null,
      (statistics) {
        if (totalExpectedDurationMs <= 0) return;
        final progress = statistics.getTime() / totalExpectedDurationMs;
        onProgress?.call(math.min(0.99, math.max(0.0, progress)));
      },
    );
    _activeSessionId = session.getSessionId();

    try {
      final returnCode = await completer.future;
      if (ReturnCode.isCancel(returnCode) || _cancelled) {
        await FileCacheManager.deleteIfExists(outputPath);
        throw const ExportCancelledException();
      }
      if (!ReturnCode.isSuccess(returnCode)) {
        final logs = await session.getLogsAsString();
        throw AudioEngineException('音频合成失败：$logs');
      }
      if (!outputFile.existsSync() || outputFile.lengthSync() <= 0) {
        throw const AudioEngineException('音频合成未生成有效文件，请重试');
      }
      onProgress?.call(1.0);
      return outputPath;
    } catch (e) {
      await FileCacheManager.deleteIfExists(outputPath);
      rethrow;
    } finally {
      _activeSessionId = null;
      _cancelled = false;
    }
  }

  @override
  void cancel() {
    _cancelled = true;
    final sessionId = _activeSessionId;
    if (sessionId != null) {
      unawaited(FFmpegKit.cancel(sessionId));
      _activeSessionId = null;
    }
  }

  static String _seconds(int ms) => (ms / 1000).toStringAsFixed(3);
}
