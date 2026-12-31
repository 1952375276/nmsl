/// 音频库与导入状态（对应需求文档 2.1 Application 状态编排层、F-01 / F-02 / F-03）
/// 使用 Riverpod 管理导入进度、已导入音频列表以及当前选中的音频源；
/// 列表通过 AudioLibraryStorage 持久化到本地 JSON，重启后自动恢复。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/errors/app_exception.dart';
import '../../core/utils/file_cache_manager.dart';
import '../../domain/models/audio_source.dart';
import '../../infrastructure/storage/audio_library_storage.dart';
import '../../infrastructure/storage/file_import_service.dart';

/// 导入服务提供者（便于后续替换为 Mock 实现）
final fileImportServiceProvider = Provider<FileImportService>(
  (ref) => FileImportService(),
);

class AudioLibraryState {
  final List<AudioSource> sources;
  final AudioSource? selectedSource;
  final bool importing;
  final double? importProgress;
  final String? errorMessage;

  /// 本地持久化是否已完成恢复（区分「尚未读完」与「确实没有音频」）
  final bool restored;

  const AudioLibraryState({
    this.sources = const [],
    this.selectedSource,
    this.importing = false,
    this.importProgress,
    this.errorMessage,
    this.restored = true,
  });

  AudioLibraryState copyWith({
    List<AudioSource>? sources,
    AudioSource? selectedSource,
    bool? importing,
    double? importProgress,
    String? errorMessage,
    bool? restored,
    bool clearSelectedSource = false,
    bool clearProgress = false,
    bool clearError = false,
  }) {
    return AudioLibraryState(
      sources: sources ?? this.sources,
      selectedSource: clearSelectedSource
          ? null
          : (selectedSource ?? this.selectedSource),
      importing: importing ?? this.importing,
      importProgress: clearProgress
          ? null
          : (importProgress ?? this.importProgress),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      restored: restored ?? this.restored,
    );
  }
}

class AudioLibraryNotifier extends Notifier<AudioLibraryState> {
  bool _disposed = false;

  @override
  AudioLibraryState build() {
    // build 若因依赖变化重跑会触发上一次 onDispose，需重置；仅真正销毁时保持 true
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    unawaited(_restore());
    return const AudioLibraryState(restored: false);
  }

  /// 启动时从本地 JSON 恢复已导入音频；源文件丢失的记录自动剔除
  Future<void> _restore() async {
    try {
      final stored = await ref.read(audioLibraryStorageProvider).load();
      if (_disposed || state.sources.isNotEmpty) return;
      final valid = <AudioSource>[];
      for (final source in stored) {
        if (await File(source.cachedPath).exists()) {
          valid.add(source);
        }
      }
      if (_disposed || state.sources.isNotEmpty) return;
      state = state.copyWith(sources: valid, restored: true);
      if (valid.length != stored.length) {
        unawaited(_persist());
      }
    } catch (_) {
      // 读取失败保持空列表，不影响使用
    } finally {
      if (!_disposed && !state.restored) {
        state = state.copyWith(restored: true);
      }
    }
  }

  Future<void> _persist() async {
    try {
      await ref.read(audioLibraryStorageProvider).save(state.sources);
    } catch (_) {
      // 持久化失败不阻塞当前导入/删除操作
    }
  }

  /// 触发文件选择 → 探测 → ASCII 缓存 → 波形抽稀，并更新状态。
  /// 返回导入成功的 [AudioSource]；用户取消或失败返回 null（错误信息见 state.errorMessage）。
  Future<AudioSource?> importAudio() async {
    if (state.importing) return null;

    state = state.copyWith(
      importing: true,
      importProgress: 0.0,
      clearError: true,
    );
    // 长耗时操作期间防止锁屏导致后台任务被挂起（文档 2.7 避坑规范 6）
    await WakelockPlus.enable();

    try {
      final source = await ref
          .read(fileImportServiceProvider)
          .pickAndCache(
            onProgress: (progress) =>
                state = state.copyWith(importProgress: progress),
          );
      if (source == null) {
        state = state.copyWith(importing: false, clearProgress: true);
        return null;
      }

      state = state.copyWith(
        sources: [source, ...state.sources],
        selectedSource: source,
        importing: false,
        clearProgress: true,
      );
      await _persist();
      return source;
    } on AppException catch (e) {
      state = state.copyWith(
        importing: false,
        errorMessage: e.message,
        clearProgress: true,
      );
      return null;
    } catch (e) {
      state = state.copyWith(
        importing: false,
        errorMessage: '导入失败，请重试：$e',
        clearProgress: true,
      );
      return null;
    } finally {
      await WakelockPlus.disable();
    }
  }

  /// 导入已缓存并提取过波形的音频（内置试玩示例使用）
  Future<void> importCachedSource(AudioSource source) async {
    final existing = state.sources.where((s) => s.id == source.id).toList();
    final remaining = state.sources.where((s) => s.id != source.id).toList();
    state = state.copyWith(
      sources: [source, ...remaining],
      selectedSource: source,
      clearError: true,
    );
    if (existing.isEmpty || existing.first.cachedPath != source.cachedPath) {
      await _persist();
    }
  }

  /// 选中某个已导入音频（如从「所有音频」点击进入裁剪页）
  void selectSource(AudioSource source) {
    state = state.copyWith(selectedSource: source, clearError: true);
  }

  /// 删除已导入音频及其缓存文件；主轨道中引用它的片段需由 SpliceNotifier 另行标记失效。
  Future<void> deleteSource(String id) async {
    final index = state.sources.indexWhere((s) => s.id == id);
    if (index < 0) return;
    final source = state.sources[index];
    state = state.copyWith(
      sources: [
        ...state.sources.sublist(0, index),
        ...state.sources.sublist(index + 1),
      ],
      clearSelectedSource: state.selectedSource?.id == id,
    );
    await FileCacheManager.deleteIfExists(source.cachedPath);
    await _persist();
  }

  void clearError() => state = state.copyWith(clearError: true);
}

final audioLibraryProvider =
    NotifierProvider<AudioLibraryNotifier, AudioLibraryState>(
      AudioLibraryNotifier.new,
    );
