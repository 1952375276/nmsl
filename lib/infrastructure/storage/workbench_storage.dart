/// 操作台本地持久化存储（主轨道片段 + 源缓存快照 + 副轨道勾选与选区）
///
/// 以 JSON 形式保存在应用私有数据目录：
/// - `splice.json`：主轨道片段与片段引用到的源音频元数据
/// - `editor.json`：副轨道勾选顺序与每条副轨道的裁剪选区
/// 重启 App 后自动恢复操作台全部状态。
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/file_cache_manager.dart';
import '../../domain/models/audio_clip.dart';
import '../../domain/models/audio_source.dart';

class SpliceWorkbenchData {
  const SpliceWorkbenchData({this.clips = const [], this.sources = const []});

  final List<AudioClip> clips;
  final List<AudioSource> sources;
}

class EditorWorkbenchData {
  const EditorWorkbenchData({
    this.selectedSourceIds = const [],
    this.ranges = const {},
  });

  final List<String> selectedSourceIds;
  final Map<String, ({int startMs, int endMs})> ranges;
}

abstract class WorkbenchStorage {
  Future<SpliceWorkbenchData?> loadSplice();
  Future<void> saveSplice(SpliceWorkbenchData data);

  Future<EditorWorkbenchData?> loadEditor();
  Future<void> saveEditor(EditorWorkbenchData data);
}

class JsonWorkbenchStorage implements WorkbenchStorage {
  JsonWorkbenchStorage({this.dirProvider});

  static const String spliceFileName = 'splice.json';
  static const String editorFileName = 'editor.json';
  final Future<Directory> Function()? dirProvider;

  Future<Directory> _dir() async => dirProvider != null
      ? await dirProvider!()
      : await FileCacheManager.dataDir;

  @override
  Future<SpliceWorkbenchData?> loadSplice() async {
    try {
      final raw = await FileCacheManager.readJsonObject(
        spliceFileName,
        dir: await _dir(),
      );
      if (raw == null) return null;
      final clipsRaw = raw['clips'];
      final sourcesRaw = raw['sources'];
      final clips = <AudioClip>[];
      if (clipsRaw is List) {
        for (final item in clipsRaw) {
          final clip = AudioClip.tryFromJson(item);
          if (clip != null) clips.add(clip);
        }
      }
      final sources = <AudioSource>[];
      if (sourcesRaw is List) {
        for (final item in sourcesRaw) {
          final source = AudioSource.tryFromJson(item);
          if (source != null) sources.add(source);
        }
      }
      return SpliceWorkbenchData(clips: clips, sources: sources);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveSplice(SpliceWorkbenchData data) async {
    await FileCacheManager.writeJsonObject(spliceFileName, {
      'clips': data.clips.map((c) => c.toJson()).toList(),
      'sources': data.sources.map((s) => s.toJson()).toList(),
    }, dir: await _dir());
  }

  @override
  Future<EditorWorkbenchData?> loadEditor() async {
    try {
      final raw = await FileCacheManager.readJsonObject(
        editorFileName,
        dir: await _dir(),
      );
      if (raw == null) return null;
      final idsRaw = raw['selectedSourceIds'];
      final rangesRaw = raw['subTrackRanges'];
      final ids = <String>[];
      if (idsRaw is List) {
        for (final id in idsRaw) {
          if (id is String && id.isNotEmpty && !ids.contains(id)) ids.add(id);
        }
      }
      final ranges = <String, ({int startMs, int endMs})>{};
      if (rangesRaw is Map) {
        for (final entry in rangesRaw.entries) {
          final key = entry.key;
          final value = entry.value;
          if (key is! String || value is! Map) continue;
          final start = value['startMs'];
          final end = value['endMs'];
          if (start is! num || end is! num) continue;
          final startMs = start.toInt();
          final endMs = end.toInt();
          if (startMs < 0 || endMs <= startMs) continue;
          ranges[key] = (startMs: startMs, endMs: endMs);
        }
      }
      return EditorWorkbenchData(selectedSourceIds: ids, ranges: ranges);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveEditor(EditorWorkbenchData data) async {
    await FileCacheManager.writeJsonObject(editorFileName, {
      'selectedSourceIds': data.selectedSourceIds,
      'subTrackRanges': {
        for (final entry in data.ranges.entries)
          entry.key: {
            'startMs': entry.value.startMs,
            'endMs': entry.value.endMs,
          },
      },
    }, dir: await _dir());
  }
}

final workbenchStorageProvider = Provider<WorkbenchStorage>(
  (ref) => JsonWorkbenchStorage(),
);
