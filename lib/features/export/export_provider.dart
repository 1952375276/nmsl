/// 导出配置、进度、取消、音乐库保存、分享与异常兜底状态
/// （对应需求文档 2.1、F-10 / F-11 / F-12 / F-13 / F-14 / F-15）
///
/// 导出复用 FfmpegAudioEngine.export：按主轨道当前片段顺序归一化拼接，
/// 应用各片段起止点、音量与淡入淡出，支持 MP3/M4A 与 128k/192k；
/// 导出前校验磁盘空间并清理临时残留，导出期间保持唤醒、显示实时进度并支持取消；
/// 合成成功后自动存入系统音乐库（Android Music/AudioClipper、iOS 文件 App 可见），
/// 结果页提供「分享」与「另存到…」。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/constants/audio_constants.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/export_error_message.dart';
import '../../core/utils/export_name_suggestion.dart';
import '../../core/utils/file_cache_manager.dart';
import '../../domain/models/export_config.dart';
import '../../domain/models/exported_work.dart';
import '../../domain/repositories/audio_engine.dart';
import '../../infrastructure/engine/ffmpeg_audio_engine.dart';
import '../../infrastructure/export/export_destination_service.dart';
import '../../infrastructure/export/export_notification_service.dart';
import '../../infrastructure/storage/export_progress_storage.dart';
import '../../infrastructure/export/share_service.dart';
import '../../infrastructure/storage/device_storage_service.dart';
import '../splice/splice_provider.dart';
import 'export_history_provider.dart';

final audioEngineProvider = Provider<AudioEngine>((ref) => FfmpegAudioEngine());

/// 导出文件 MIME 类型，供 Android SAF / MediaStore / iOS 文件选择器使用
String exportMimeType(ExportFormat format) =>
    format == ExportFormat.mp3 ? 'audio/mpeg' : 'audio/mp4';

final exportDirProvider = FutureProvider<Directory>(
  (ref) => FileCacheManager.exportDir,
);

/// 导出期间保持屏幕唤醒的控制器抽象，便于单元测试注入
abstract class WakelockController {
  Future<void> enable();
  Future<void> disable();
}

class _WakelockPlusController implements WakelockController {
  @override
  Future<void> enable() => WakelockPlus.enable();

  @override
  Future<void> disable() => WakelockPlus.disable();
}

final wakelockControllerProvider = Provider<WakelockController>(
  (ref) => _WakelockPlusController(),
);

class ExportState {
  final ExportFormat format;
  final ExportBitrate bitrate;
  final String outputName;
  final bool exporting;

  /// 正在自动存入音乐库 / 文件 App 可见目录
  final bool savingToLibrary;

  /// 正在调起系统另存到面板
  final bool savingToDestination;

  /// 正在调起系统分享面板
  final bool sharing;
  final double progress;

  /// 应用内持久副本路径（另存到取消时仍可找到文件）
  final String? outputPath;

  /// 自动保存到的公开位置显示名（Android `Music/AudioClipper/xxx`；iOS `「文件」App/AudioClipper/xxx`）
  final String? libraryLocation;

  /// 用户通过系统保存面板选定的目标显示名
  final String? savedDestinationName;

  /// 本次导出在「导出」Tab 历史记录中的 ID
  final String? workId;

  /// 成功 / 提示类文案（页面顶部 Toast 展示后清除）
  final String? successMessage;
  final String? errorMessage;
  final bool cancelled;

  /// 上次异常退出遗留的未完成导出记录
  final InterruptedExportInfo? interruptedExport;

  /// 失败是否可一键重试（源文件失效等不可重试场景为 false）
  final bool canRetryError;

  const ExportState({
    this.format = ExportFormat.mp3,
    this.bitrate = ExportBitrate.kbps192,
    this.outputName = '音频剪辑',
    this.exporting = false,
    this.savingToLibrary = false,
    this.savingToDestination = false,
    this.sharing = false,
    this.progress = 0,
    this.outputPath,
    this.libraryLocation,
    this.savedDestinationName,
    this.workId,
    this.successMessage,
    this.errorMessage,
    this.cancelled = false,
    this.interruptedExport,
    this.canRetryError = false,
  });

  String get sanitizedName => FileCacheManager.sanitizeOutputName(outputName);

  ExportConfig get config => ExportConfig(
        format: format,
        bitrate: bitrate,
        outputFileName: sanitizedName,
      );

  /// 是否有进行中的导出 / 保存 / 分享动作
  bool get busy =>
      exporting || savingToLibrary || savingToDestination || sharing;

  /// 按码率 × 时长 × 安全系数预估输出磁盘占用（字节）
  int estimateBytes(int totalDurationMs) =>
      (bitrate.value * 1000 / 8 * (totalDurationMs / 1000) *
              kExportDiskSafetyFactor)
          .round();

  ExportState copyWith({
    ExportFormat? format,
    ExportBitrate? bitrate,
    String? outputName,
    bool? exporting,
    bool? savingToLibrary,
    bool? savingToDestination,
    bool? sharing,
    double? progress,
    String? outputPath,
    String? libraryLocation,
    String? savedDestinationName,
    String? workId,
    String? successMessage,
    String? errorMessage,
    bool? cancelled,
    InterruptedExportInfo? interruptedExport,
    bool? canRetryError,
    bool clearOutputPath = false,
    bool clearLibraryLocation = false,
    bool clearSavedDestination = false,
    bool clearWorkId = false,
    bool clearSuccess = false,
    bool clearError = false,
    bool clearInterruptedExport = false,
  }) =>
      ExportState(
        format: format ?? this.format,
        bitrate: bitrate ?? this.bitrate,
        outputName: outputName ?? this.outputName,
        exporting: exporting ?? this.exporting,
        savingToLibrary: savingToLibrary ?? this.savingToLibrary,
        savingToDestination: savingToDestination ?? this.savingToDestination,
        sharing: sharing ?? this.sharing,
        progress: progress ?? this.progress,
        outputPath: clearOutputPath ? null : (outputPath ?? this.outputPath),
        libraryLocation:
            clearLibraryLocation ? null : (libraryLocation ?? this.libraryLocation),
        savedDestinationName: clearSavedDestination
            ? null
            : (savedDestinationName ?? this.savedDestinationName),
        workId: clearWorkId ? null : (workId ?? this.workId),
        successMessage:
            clearSuccess ? null : (successMessage ?? this.successMessage),
        errorMessage:
            clearError ? null : (errorMessage ?? this.errorMessage),
        cancelled: cancelled ?? this.cancelled,
        interruptedExport: clearInterruptedExport
            ? null
            : (interruptedExport ?? this.interruptedExport),
        canRetryError: clearError
            ? (canRetryError ?? false)
            : (canRetryError ?? this.canRetryError),
      );
}

class ExportNotifier extends Notifier<ExportState> {
  bool _running = false;
  bool _sharing = false;
  bool _nameEdited = false;
  bool _restoreStarted = false;
  bool _disposed = false;
  int _lastNotifiedPercent = -1;
  DateTime? _lastNotifyAt;

  @override
  ExportState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    if (!_restoreStarted) {
      _restoreStarted = true;
      unawaited(_restoreInterrupted());
    }
    return const ExportState();
  }

  Future<void> _restoreInterrupted() async {
    final info = await ref.read(exportProgressStorageProvider).load();
    if (info == null || _disposed) return;
    state = state.copyWith(interruptedExport: info);
  }

  /// 清除上次未完成导出的提示标记
  Future<void> clearInterruptedExport() async {
    await ref.read(exportProgressStorageProvider).clear();
    state = state.copyWith(clearInterruptedExport: true);
  }

  /// 对最近一次失败导出一键重试
  Future<void> retryExport() async {
    if (!state.canRetryError || state.busy || _running) return;
    await startExport();
  }

  /// 根据主轨道内容与当天已有导出记录生成智能默认文件名。
  /// 用户手动输入过文件名后不再自动覆盖。
  void refreshSuggestedName({DateTime? now}) {
    if (_nameEdited || state.busy) return;
    final splice = ref.read(spliceProvider);
    final base = suggestExportName(splice.clips, splice.sources, now: now);
    final date = now ?? DateTime.now();
    final sameDayCount = ref
        .read(exportHistoryProvider)
        .where((w) {
          final created = DateTime.fromMillisecondsSinceEpoch(w.createdAtMs);
          return created.year == date.year &&
              created.month == date.month &&
              created.day == date.day &&
              w.fileName.startsWith(base);
        })
        .length;
    final suggested = suggestExportName(
      splice.clips,
      splice.sources,
      now: date,
      existingSameDayCount: sameDayCount,
    );
    if (suggested != state.outputName) {
      state = _clearResult(state).copyWith(
        outputName: suggested,
        clearError: true,
      );
    }
  }

  ExportState _clearResult(ExportState current) => current.copyWith(
        clearOutputPath: true,
        clearLibraryLocation: true,
        clearSavedDestination: true,
        clearWorkId: true,
        clearSuccess: true,
      );

  void setFormat(ExportFormat format) {
    if (state.busy) return;
    state = _clearResult(state).copyWith(format: format, clearError: true);
  }

  void setBitrate(ExportBitrate bitrate) {
    if (state.busy) return;
    state = _clearResult(state).copyWith(bitrate: bitrate, clearError: true);
  }

  void setOutputName(String name) {
    if (state.busy) return;
    _nameEdited = true;
    state = _clearResult(state).copyWith(outputName: name, clearError: true);
  }

  /// 开始导出；重复调用直接忽略，避免双击触发多次 FFmpeg 任务。
  /// 合成完成后自动存入手机音乐库（Android Music/AudioClipper / iOS 文件 App），
  /// 并在成功提示中给出导出路径；需要其他位置时可点结果页「另存到…」。
  Future<void> startExport() async {
    if (state.busy || _running) return;

    final splice = ref.read(spliceProvider);
    final clips = splice.clips;
    if (clips.isEmpty) {
      state = state.copyWith(errorMessage: '主轨道还没有片段，请先加入片段');
      return;
    }
    for (final clip in clips) {
      if (!splice.sources.containsKey(clip.sourceId)) {
        state = state.copyWith(errorMessage: '源文件已失效，请重新导入后再试');
        return;
      }
    }
    if (!_nameEdited) refreshSuggestedName();

    final name = state.sanitizedName;
    if (name.isEmpty) {
      state = state.copyWith(errorMessage: '请输入有效的导出文件名');
      return;
    }

    // F-15 导出前磁盘空间预估校验（查询失败时不阻塞导出）
    final estimatedBytes = state.estimateBytes(splice.totalDurationMs);
    _running = true;
    await ref.read(exportNotificationControllerProvider).requestPermission();
    final freeBytes = await ref.read(deviceStorageServiceProvider).freeBytes();
    if (freeBytes != null && freeBytes < estimatedBytes) {
      _running = false;
      state = state.copyWith(
        errorMessage: InsufficientStorageException(
          '手机存储空间不足，请清理后重试（本次导出约需 ${_formatBytes(estimatedBytes)}）',
        ).message,
        canRetryError: true,
      );
      return;
    }

    final dir = await ref.read(exportDirProvider.future);
    // F-15 导出前清理上次异常退出 / 取消残留的 .tmp_ 半成品
    try {
      await FileCacheManager.cleanExportTempFiles(dir);
    } catch (_) {
      // 清理失败不影响本次导出
    }

    final outputPath = '${dir.path}/$name.${state.config.extension}';
    final tempPath =
        '${dir.path}/.tmp_${DateTime.now().microsecondsSinceEpoch}.${state.config.extension}';
    final sources = splice.sources.values.toList();
    final config = state.config;
    final suggestedName = '$name.${config.extension}';
    final mimeType = exportMimeType(config.format);

    state = state.copyWith(
      exporting: true,
      savingToLibrary: false,
      sharing: false,
      progress: 0,
      cancelled: false,
      clearError: true,
      clearOutputPath: true,
      clearLibraryLocation: true,
      clearSavedDestination: true,
      clearWorkId: true,
      clearSuccess: true,
    );
    final wakelock = ref.read(wakelockControllerProvider);
    await wakelock.enable();
    final notification = ref.read(exportNotificationControllerProvider);
    final progressStorage = ref.read(exportProgressStorageProvider);
    final startedAtMs = DateTime.now().millisecondsSinceEpoch;
    _lastNotifiedPercent = -1;
    _lastNotifyAt = null;
    await notification.start('导出中：$name');
    await progressStorage.save(
      InterruptedExportInfo(
        name: suggestedName,
        progress: 0,
        startedAtMs: startedAtMs,
      ),
    );

    try {
      await ref.read(audioEngineProvider).export(
            clips: clips,
            sources: sources,
            config: config,
            outputPath: tempPath,
            onProgress: (progress) {
              final clamped = progress.clamp(0.0, 0.99);
              if (state.exporting) {
                state = state.copyWith(progress: clamped);
              }
              final now = DateTime.now();
              final percent = (clamped * 100).round();
              if (percent != _lastNotifiedPercent &&
                  (_lastNotifyAt == null ||
                      now.difference(_lastNotifyAt!) >=
                          const Duration(milliseconds: 250))) {
                _lastNotifiedPercent = percent;
                _lastNotifyAt = now;
                unawaited(notification.update(percent, name));
                if (percent % 10 == 0) {
                  unawaited(progressStorage.save(
                    InterruptedExportInfo(
                      name: suggestedName,
                      progress: clamped,
                      startedAtMs: startedAtMs,
                    ),
                  ));
                }
              }
            },
          );
      // 合成成功：先落为应用内持久副本，再自动写入公开音乐库
      final finalFile = File(outputPath);
      if (await finalFile.exists()) await finalFile.delete();
      final tempFile = File(tempPath);
      if (await tempFile.exists()) await tempFile.rename(outputPath);

      state = state.copyWith(
        exporting: false,
        savingToLibrary: true,
        progress: 1.0,
        outputPath: outputPath,
        cancelled: false,
      );

      String? libraryLocation;
      String? libraryUri;
      String? libraryNote;
      try {
        final saved = await ref
            .read(exportDestinationServiceProvider)
            .saveToMusicLibrary(
              sourcePath: outputPath,
              suggestedName: suggestedName,
              mimeType: mimeType,
            );
        libraryLocation = saved.displayName;
        libraryUri = saved.uri;
      } catch (e) {
        libraryNote = e is AppException ? e.message : '未能存入音乐库';
      }

      // 写入本地持久化导出记录（「导出」Tab 展示的数据源）
      final work = ExportedWork(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        fileName: suggestedName,
        appPath: outputPath,
        libraryLocation: libraryLocation,
        libraryUri: libraryUri,
        format: config.format,
        bitrate: config.bitrate,
        durationMs: splice.totalDurationMs,
        sizeBytes: await _safeFileLength(outputPath),
        createdAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      try {
        await ref.read(exportHistoryProvider.notifier).add(work);
      } catch (_) {
        // 历史记录写入失败不影响导出成功
      }
      _nameEdited = false;

      final location = libraryLocation ?? outputPath;
      await progressStorage.clear();
      state = state.copyWith(
        exporting: false,
        savingToLibrary: false,
        progress: 1.0,
        outputPath: outputPath,
        libraryLocation: libraryLocation,
        workId: work.id,
        cancelled: false,
        clearError: true,
        clearInterruptedExport: true,
        successMessage: libraryLocation != null
            ? '导出成功：$location，可在「导出」Tab 查看与管理'
            : '导出成功：$location'
                '，可在「导出」Tab 查看与管理（${libraryNote ?? '未能存入音乐库'}）',
      );
      await notification.complete(
        title: '导出完成',
        body: state.successMessage ?? suggestedName,
        failed: false,
      );
    } on ExportCancelledException {
      await FileCacheManager.deleteIfExists(tempPath);
      await progressStorage.clear();
      state = state.copyWith(
        exporting: false,
        savingToLibrary: false,
        progress: 0,
        cancelled: true,
        errorMessage: '已取消导出',
        clearOutputPath: true,
        clearLibraryLocation: true,
        clearSavedDestination: true,
        clearWorkId: true,
        clearSuccess: true,
        clearInterruptedExport: true,
      );
    } on AppException catch (e) {
      await FileCacheManager.deleteIfExists(tempPath);
      await progressStorage.clear();
      final failure = classifyExportFailure(e);
      state = state.copyWith(
        exporting: false,
        savingToLibrary: false,
        progress: 0,
        errorMessage: failure.reason,
        canRetryError: failure.retryable,
        clearOutputPath: true,
        clearLibraryLocation: true,
        clearSavedDestination: true,
        clearWorkId: true,
        clearSuccess: true,
        clearInterruptedExport: true,
      );
      await notification.complete(
        title: '导出失败',
        body: failure.reason,
        failed: true,
      );
    } catch (e) {
      await FileCacheManager.deleteIfExists(tempPath);
      await progressStorage.clear();
      final failure = classifyExportFailure(e);
      state = state.copyWith(
        exporting: false,
        savingToLibrary: false,
        progress: 0,
        errorMessage: failure.reason,
        canRetryError: failure.retryable,
        clearOutputPath: true,
        clearLibraryLocation: true,
        clearSavedDestination: true,
        clearWorkId: true,
        clearSuccess: true,
        clearInterruptedExport: true,
      );
      await notification.complete(
        title: '导出失败',
        body: failure.reason,
        failed: true,
      );
    } finally {
      await wakelock.disable();
      _running = false;
      if (state.savingToLibrary) {
        state = state.copyWith(savingToLibrary: false);
      }
    }
  }

  /// 结果页「打开目录」：打开本次导出自动存入的音乐库/文件目录
  Future<void> openOutputDirectory() async {
    final workId = state.workId;
    final work = workId == null
        ? null
        : ref.read(exportHistoryProvider).cast<ExportedWork?>().firstWhere(
              (item) => item?.id == workId,
              orElse: () => null,
            );
    if (work == null) {
      state = state.copyWith(errorMessage: '暂无可打开的导出目录，请先重新导出');
      return;
    }
    var directory = 'Music/AudioClipper';
    final location = work.libraryLocation;
    if (location != null && location.contains('/')) {
      directory = location.substring(0, location.lastIndexOf('/'));
    }
    try {
      await ref.read(exportDestinationServiceProvider).openDirectory(
            relativeDirectory: directory,
            fileUri: work.libraryUri,
          );
    } on AppException catch (e) {
      state = state.copyWith(errorMessage: e.message);
    } catch (e) {
      state = state.copyWith(errorMessage: '打开目录失败：$e');
    }
  }

  /// 结果页「另存到…」：从应用内副本调起系统保存面板
  Future<void> saveToChosenDestination() async {
    if (state.busy || _running) return;
    final path = state.outputPath;
    if (path == null || !File(path).existsSync()) {
      state = state.copyWith(errorMessage: '导出文件不存在，请重新导出');
      return;
    }
    _running = true;
    state = state.copyWith(savingToDestination: true, clearError: true);
    try {
      await _pickDestination(
        sourcePath: path,
        suggestedName: '${state.sanitizedName}.${state.config.extension}',
        mimeType: exportMimeType(state.format),
      );
    } finally {
      state = state.copyWith(savingToDestination: false);
      _running = false;
    }
  }

  Future<void> _pickDestination({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async {
    try {
      final destination = await ref
          .read(exportDestinationServiceProvider)
          .pickAndSave(
            sourcePath: sourcePath,
            suggestedName: suggestedName,
            mimeType: mimeType,
          );
      if (destination != null) {
        state = state.copyWith(
          savedDestinationName: destination.displayName,
          successMessage: '已另存到：${destination.displayName}',
          clearError: true,
        );
        final workId = state.workId;
        if (workId != null) {
          final history = ref.read(exportHistoryProvider);
          for (final work in history) {
            if (work.id == workId) {
              unawaited(ref.read(exportHistoryProvider.notifier).update(
                    work.copyWith(savedDestinationName: destination.displayName),
                  ));
              break;
            }
          }
        }
      }
    } on AppException catch (e) {
      state = state.copyWith(errorMessage: e.message);
    } catch (e) {
      state = state.copyWith(
        errorMessage: '保存失败：$e（文件仍在应用目录，可点「另存到…」重试）',
      );
    }
  }

  /// F-14 结果页「分享」：调起系统原生分享面板发送音频文件
  Future<void> shareExport() async {
    if (state.busy || _running || _sharing) return;
    final path = state.outputPath;
    if (path == null || !File(path).existsSync()) {
      state = state.copyWith(errorMessage: '导出文件不存在，请重新导出');
      return;
    }
    _sharing = true;
    state = state.copyWith(sharing: true, clearError: true);
    try {
      final outcome = await ref.read(shareServiceProvider).shareFile(
            path: path,
            subject: state.sanitizedName,
          );
      if (outcome == ShareOutcome.unavailable) {
        state = state.copyWith(errorMessage: '当前设备不支持系统分享');
      }
      // success / dismissed：系统面板已给出反馈，不再额外提示
    } on AppException catch (e) {
      state = state.copyWith(errorMessage: e.message);
    } catch (e) {
      state = state.copyWith(errorMessage: '分享失败，请重试：$e');
    } finally {
      state = state.copyWith(sharing: false);
      _sharing = false;
    }
  }

  /// 取消当前 FFmpeg 任务（半成品由引擎清理）
  Future<void> cancelExport() async {
    if (!state.exporting) return;
    ref.read(audioEngineProvider).cancel();
  }

  void clearError() => state = state.copyWith(clearError: true);

  void clearSuccessMessage() => state = state.copyWith(clearSuccess: true);

  static Future<int> _safeFileLength(String path) async {
    try {
      return await File(path).length();
    } catch (_) {
      return 0;
    }
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

final exportProvider = NotifierProvider<ExportNotifier, ExportState>(
  ExportNotifier.new,
);
