// 操作台本地持久化单测：主轨道片段/源缓存、副轨道勾选与选区、试听合成缓存跨重启恢复
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioclipper/core/utils/clip_timeline.dart';
import 'package:audioclipper/domain/models/audio_clip.dart';
import 'package:audioclipper/domain/models/audio_source.dart';
import 'package:audioclipper/features/editor/editor_provider.dart';
import 'package:audioclipper/features/library/audio_library_provider.dart';
import 'package:audioclipper/features/splice/splice_provider.dart';
import 'package:audioclipper/infrastructure/player/preview_player_service.dart';
import 'package:audioclipper/infrastructure/player/timeline_preview_service.dart';
import 'package:audioclipper/infrastructure/storage/workbench_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryWorkbenchStorage implements WorkbenchStorage {
  _MemoryWorkbenchStorage({this.splice, this.loadEditorDelay = Duration.zero});

  SpliceWorkbenchData? splice;
  EditorWorkbenchData? editor;
  final Duration loadEditorDelay;
  int spliceSaves = 0;
  int editorSaves = 0;

  @override
  Future<SpliceWorkbenchData?> loadSplice() async => splice;

  @override
  Future<void> saveSplice(SpliceWorkbenchData data) async {
    splice = SpliceWorkbenchData(
      clips: List.of(data.clips),
      sources: List.of(data.sources),
    );
    spliceSaves++;
  }

  @override
  Future<EditorWorkbenchData?> loadEditor() async {
    if (loadEditorDelay > Duration.zero) {
      await Future<void>.delayed(loadEditorDelay);
    }
    return editor;
  }

  @override
  Future<void> saveEditor(EditorWorkbenchData data) async {
    editor = EditorWorkbenchData(
      selectedSourceIds: List.of(data.selectedSourceIds),
      ranges: Map.of(data.ranges),
    );
    editorSaves++;
  }
}

class _FakePreviewPlayer implements PreviewPlayerController {
  final _controller = StreamController<PreviewPlayerSnapshot>.broadcast();
  @override
  Stream<PreviewPlayerSnapshot> get snapshotStream => _controller.stream;
  @override
  PreviewPlayerSnapshot snapshot = const PreviewPlayerSnapshot();
  @override
  Future<void> play(
    String path, {
    required int startMs,
    required int endMs,
  }) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seekTo(int positionMs) async {}
  @override
  void scheduleRangeUpdate({
    required String path,
    required int startMs,
    required int endMs,
  }) {}
  @override
  Future<void> dispose() async => _controller.close();
}

class _FakeTimelinePlayer implements TimelinePlayerController {
  final _controller = StreamController<TimelinePlayerSnapshot>.broadcast();
  @override
  Stream<TimelinePlayerSnapshot> get snapshotStream => _controller.stream;
  @override
  TimelinePlayerSnapshot get snapshot => const TimelinePlayerSnapshot();
  @override
  Future<void> play(List<AudioClip> clips, List<AudioSource> sources) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seekTo(int positionMs) async {}
  @override
  Future<void> invalidate() async {}
  @override
  Future<void> dispose() async => _controller.close();
}

class _FakeLibrary extends AudioLibraryNotifier {
  _FakeLibrary(this.items);
  final List<AudioSource> items;
  @override
  AudioLibraryState build() =>
      AudioLibraryState(sources: items, selectedSource: items.firstOrNull);
}

/// 模拟真实启动：先返回 restored=false，稍后才恢复出音频列表（会触发 editorProvider 重建）
class _DelayedLibrary extends AudioLibraryNotifier {
  _DelayedLibrary(this.items, {this.delay = const Duration(milliseconds: 30)});
  final List<AudioSource> items;
  final Duration delay;
  @override
  AudioLibraryState build() {
    unawaited(_restoreLater());
    return const AudioLibraryState(restored: false);
  }

  Future<void> _restoreLater() async {
    await Future<void>.delayed(delay);
    state = AudioLibraryState(
      sources: items,
      selectedSource: items.firstOrNull,
      restored: true,
    );
  }
}

Future<void> waitFor(bool Function() condition, {int tries = 100}) async {
  for (var i = 0; i < tries; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('audioclipper_workbench_');
  });

  tearDown(() async {
    TimelinePreviewService.debugCacheDir = null;
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  AudioSource makeSource(
    String id, {
    String? cachedPath,
    int durationMs = 20000,
  }) => AudioSource(
    id: id,
    originalName: '$id.wav',
    cachedPath: cachedPath ?? '${tempDir.path}/$id.wav',
    durationMs: durationMs,
    sampleRate: 44100,
    channels: 1,
    peaks: const [0.2, 0.8, 0.4],
  );

  AudioClip makeClip(
    String clipId,
    String sourceId, {
    int startMs = 1000,
    int endMs = 5000,
    double volume = 1.0,
    int fadeInMs = 20,
    int fadeOutMs = 20,
  }) => AudioClip(
    clipId: clipId,
    sourceId: sourceId,
    startMs: startMs,
    endMs: endMs,
    volume: volume,
    fadeInMs: fadeInMs,
    fadeOutMs: fadeOutMs,
  );

  ProviderContainer makeSpliceContainer(
    WorkbenchStorage storage, {
    _FakeTimelinePlayer? timelinePlayer,
  }) => ProviderContainer(
    overrides: [
      workbenchStorageProvider.overrideWithValue(storage),
      splicePlayerProvider.overrideWithValue(_FakePreviewPlayer()),
      mainTrackPlayerProvider.overrideWithValue(
        timelinePlayer ?? _FakeTimelinePlayer(),
      ),
    ],
  );

  test('AudioClip JSON 序列化与损坏数据容错', () {
    final clip = makeClip(
      'c1',
      's1',
      volume: 0.5,
      fadeInMs: 100,
      fadeOutMs: 200,
    );
    final decoded = AudioClip.tryFromJson(
      jsonDecode(jsonEncode(clip.toJson())),
    );
    expect(decoded, isNotNull);
    expect(decoded!.clipId, 'c1');
    expect(decoded.sourceId, 's1');
    expect(decoded.startMs, 1000);
    expect(decoded.endMs, 5000);
    expect(decoded.volume, 0.5);
    expect(decoded.fadeInMs, 100);
    expect(decoded.fadeOutMs, 200);

    expect(AudioClip.tryFromJson(null), isNull);
    expect(AudioClip.tryFromJson({'clipId': 'x'}), isNull);
    expect(
      AudioClip.tryFromJson({
        'clipId': 'c',
        'sourceId': 's',
        'startMs': 5000,
        'endMs': 1000,
      }),
      isNull,
    );
    expect(
      AudioClip.tryFromJson({
        'clipId': 'c',
        'sourceId': 's',
        'startMs': 0,
        'endMs': 3000,
        'volume': 9.0,
      }),
      isNull,
    );
  });

  test('JsonWorkbenchStorage 主轨道与副轨道数据落盘并跨实例读取', () async {
    final store = JsonWorkbenchStorage(dirProvider: () async => tempDir);
    final source = makeSource('s1');
    final clip = makeClip('c1', 's1');
    await store.saveSplice(
      SpliceWorkbenchData(clips: [clip], sources: [source]),
    );
    await store.saveEditor(
      EditorWorkbenchData(
        selectedSourceIds: const ['s1', 's2'],
        ranges: const {
          's1': (startMs: 1000, endMs: 8000),
          's2': (startMs: 0, endMs: 20000),
        },
      ),
    );

    final reloadedStore = JsonWorkbenchStorage(
      dirProvider: () async => tempDir,
    );
    final splice = await reloadedStore.loadSplice();
    expect(splice, isNotNull);
    expect(splice!.clips.single.clipId, 'c1');
    expect(splice.clips.single.volume, 1.0);
    expect(splice.sources.single.id, 's1');
    expect(splice.sources.single.originalName, 's1.wav');

    final editor = await reloadedStore.loadEditor();
    expect(editor, isNotNull);
    expect(editor!.selectedSourceIds, ['s1', 's2']);
    expect(editor.ranges['s1'], (startMs: 1000, endMs: 8000));
    expect(editor.ranges['s2'], (startMs: 0, endMs: 20000));

    // 损坏 JSON 容错
    await File('${tempDir.path}/${JsonWorkbenchStorage.spliceFileName}')
        .writeAsString('{broken');
    expect(await reloadedStore.loadSplice(), isNull);

    // 逐条跳过非法记录
    await File('${tempDir.path}/${JsonWorkbenchStorage.spliceFileName}')
        .writeAsString(
          jsonEncode({
            'clips': [
              clip.toJson(),
              {'clipId': 'bad'},
            ],
            'sources': [
              source.toJson(),
              {'id': 'bad'},
            ],
          }),
        );
    final tolerant = await reloadedStore.loadSplice();
    expect(tolerant!.clips, hasLength(1));
    expect(tolerant.sources, hasLength(1));
  });

  test('主轨道启动恢复片段与源，缺失源文件保留失效片段，合成缓存有效时恢复整合条', () async {
    final okFile = File('${tempDir.path}/s_ok.wav')
      ..writeAsBytesSync([1, 2, 3]);
    final sourceOk = makeSource('s_ok', cachedPath: okFile.path);
    final sourceMissing = makeSource('s_missing');
    final clipOk = makeClip('c_ok', 's_ok');
    final clipBad = makeClip('c_bad', 's_missing');
    final cacheDir = Directory('${tempDir.path}/cache')..createSync();
    final clips = [clipOk, clipBad];
    final validSources = [sourceOk];
    File('${cacheDir.path}/timeline_preview.m4a').writeAsBytesSync([1, 2]);
    File('${cacheDir.path}/timeline_preview.sig')
        .writeAsStringSync(timelineSignature(clips, validSources));
    TimelinePreviewService.debugCacheDir = cacheDir;

    final storage = _MemoryWorkbenchStorage(
      splice: SpliceWorkbenchData(
        clips: clips,
        sources: [sourceOk, sourceMissing],
      ),
    );
    final container = makeSpliceContainer(storage);
    addTearDown(container.dispose);

    await waitFor(() => container.read(spliceProvider).clips.isNotEmpty);
    final state = container.read(spliceProvider);
    expect(state.clips.map((c) => c.clipId).toList(), ['c_ok', 'c_bad']);
    expect(state.clips.first.startMs, 1000);
    expect(state.clips.first.endMs, 5000);
    expect(state.clips.first.volume, 1.0);
    expect(state.sources.keys.toList(), ['s_ok']);
    expect(state.sourceOf(state.clips.first), isNotNull);
    expect(state.sourceOf(state.clips.last), isNull);
    await waitFor(() => container.read(spliceProvider).timelineSynthesized);
    expect(container.read(spliceProvider).timelineSynthesized, isTrue);
  });

  test('合成缓存签名不一致时重启后不恢复整合条', () async {
    final okFile = File('${tempDir.path}/s_ok.wav')
      ..writeAsBytesSync([1, 2, 3]);
    final sourceOk = makeSource('s_ok', cachedPath: okFile.path);
    final clip = makeClip('c_ok', 's_ok');
    final cacheDir = Directory('${tempDir.path}/cache')..createSync();
    File('${cacheDir.path}/timeline_preview.m4a').writeAsBytesSync([1, 2]);
    // 写入旧签名（例如片段音量已变化）
    File('${cacheDir.path}/timeline_preview.sig').writeAsStringSync(
      timelineSignature([clip.copyWith(volume: 0.5)], [sourceOk]),
    );
    TimelinePreviewService.debugCacheDir = cacheDir;

    final storage = _MemoryWorkbenchStorage(
      splice: SpliceWorkbenchData(clips: [clip], sources: [sourceOk]),
    );
    final container = makeSpliceContainer(storage);
    addTearDown(container.dispose);

    await waitFor(() => container.read(spliceProvider).clips.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(container.read(spliceProvider).timelineSynthesized, isFalse);
  });

  test('主轨道新增/调参/排序/删除/清空均自动落盘', () async {
    final storage = _MemoryWorkbenchStorage();
    final container = makeSpliceContainer(storage);
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);
    final sourceA = makeSource('s_a');
    final sourceB = makeSource('s_b');

    final clipId = notifier.addClip(
      source: sourceA,
      startMs: 500,
      endMs: 4500,
      volume: 1.0,
      fadeInMs: 20,
      fadeOutMs: 20,
    );
    await waitFor(() => storage.splice?.clips.length == 1);
    expect(storage.splice!.clips.single.clipId, clipId);
    expect(storage.splice!.sources.single.id, 's_a');

    notifier.updateClipParams(clipId, volume: 0.6, fadeInMs: 100);
    await waitFor(() => storage.splice!.clips.single.volume == 0.6);
    expect(storage.splice!.clips.single.fadeInMs, 100);

    notifier.addClip(
      source: sourceB,
      startMs: 0,
      endMs: 2000,
      volume: 1.0,
      fadeInMs: 20,
      fadeOutMs: 20,
    );
    await waitFor(() => storage.splice!.clips.length == 2);
    notifier.moveClipTo(0, 1);
    await waitFor(() => storage.splice!.clips.first.sourceId == 's_b');
    expect(storage.splice!.clips.last.sourceId, 's_a');

    await notifier.removeClip(clipId);
    await waitFor(() => storage.splice!.clips.length == 1);
    expect(storage.splice!.sources.map((s) => s.id), ['s_b']);

    await notifier.clear();
    await waitFor(() => storage.splice!.clips.isEmpty);
    expect(storage.splice!.sources, isEmpty);
  });

  test('副轨道勾选与选区持久化，重启后恢复并过滤失效音频、钳制越界选区', () async {
    final s1 = makeSource('s1', durationMs: 20000);
    final s2 = makeSource('s2', durationMs: 30000);
    final storage = _MemoryWorkbenchStorage();

    ProviderContainer makeEditorContainer(List<AudioSource> items) =>
        ProviderContainer(
          overrides: [
            workbenchStorageProvider.overrideWithValue(storage),
            audioLibraryProvider.overrideWith(() => _FakeLibrary(items)),
            previewPlayerServiceProvider.overrideWithValue(
              _FakePreviewPlayer(),
            ),
            splicePlayerProvider.overrideWithValue(_FakePreviewPlayer()),
            mainTrackPlayerProvider.overrideWithValue(_FakeTimelinePlayer()),
          ],
        );

    final container1 = makeEditorContainer([s1, s2]);
    addTearDown(container1.dispose);
    final editorNotifier = container1.read(editorProvider.notifier);
    await editorNotifier.toggleSubTrack('s1');
    await editorNotifier.toggleSubTrack('s2');
    editorNotifier.setSubTrackRange('s1', startMs: 1000, endMs: 5000);
    await waitFor(
      () =>
          storage.editor?.selectedSourceIds.length == 2 &&
          storage.editor?.ranges['s1'] == (startMs: 1000, endMs: 5000),
    );
    expect(storage.editor!.selectedSourceIds, ['s1', 's2']);
    expect(storage.editor!.ranges['s2'], (startMs: 0, endMs: 30000));

    // 构造重启后数据：含已删除音频 ghost 与越界选区
    storage.editor = EditorWorkbenchData(
      selectedSourceIds: const ['ghost', 's1', 's2'],
      ranges: const {
        'ghost': (startMs: 0, endMs: 1000),
        's1': (startMs: 15000, endMs: 99999),
        's2': (startMs: 500, endMs: 1200),
      },
    );
    final container2 = makeEditorContainer([s1, s2]);
    addTearDown(container2.dispose);
    await waitFor(
      () => container2.read(editorProvider).selectedSourceIds.isNotEmpty,
    );
    final restored = container2.read(editorProvider);
    expect(restored.selectedSourceIds, ['s1', 's2']);
    expect(restored.rangeOf('s1'), (startMs: 15000, endMs: 20000));
    expect(restored.rangeOf('s2'), (startMs: 500, endMs: 1200));

    // 恢复时被过滤的 ghost 同步回写
    await waitFor(() => storage.editor?.selectedSourceIds.length == 2);
    expect(storage.editor!.selectedSourceIds, ['s1', 's2']);
  });

  test('副轨道缓存跨重启真实落盘恢复（JsonWorkbenchStorage）', () async {
    final s1 = makeSource('s1', durationMs: 20000);
    final s2 = makeSource('s2', durationMs: 30000);
    final storage = JsonWorkbenchStorage(dirProvider: () async => tempDir);

    ProviderContainer makeEditorContainer() => ProviderContainer(
      overrides: [
        workbenchStorageProvider.overrideWithValue(storage),
        audioLibraryProvider.overrideWith(() => _FakeLibrary([s1, s2])),
        previewPlayerServiceProvider.overrideWithValue(_FakePreviewPlayer()),
        splicePlayerProvider.overrideWithValue(_FakePreviewPlayer()),
        mainTrackPlayerProvider.overrideWithValue(_FakeTimelinePlayer()),
      ],
    );

    final container1 = makeEditorContainer();
    addTearDown(container1.dispose);
    final notifier = container1.read(editorProvider.notifier);
    await notifier.toggleSubTrack('s1');
    await notifier.toggleSubTrack('s2');
    notifier.setSubTrackRange('s1', startMs: 2000, endMs: 6000);
    await waitFor(() {
      final file = File('${tempDir.path}/${JsonWorkbenchStorage.editorFileName}');
      if (!file.existsSync()) return false;
      try {
        final decoded = jsonDecode(file.readAsStringSync()) as Map;
        final ids = decoded['selectedSourceIds'] as List?;
        final ranges = decoded['subTrackRanges'] as Map?;
        final s1 = ranges?['s1'] as Map?;
        return ids?.length == 2 &&
            s1?['startMs'] == 2000 &&
            s1?['endMs'] == 6000;
      } catch (_) {
        return false;
      }
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));

    final container2 = makeEditorContainer();
    addTearDown(container2.dispose);
    await waitFor(
      () => container2.read(editorProvider).selectedSourceIds.isNotEmpty,
    );
    final restored = container2.read(editorProvider);
    expect(restored.selectedSourceIds, ['s1', 's2']);
    expect(restored.rangeOf('s1'), (startMs: 2000, endMs: 6000));
    expect(restored.rangeOf('s2'), (startMs: 0, endMs: 30000));
  });

  test('音频库异步恢复触发重建后，副轨道仍能恢复并继续落盘', () async {
    final s1 = makeSource('s1', durationMs: 20000);
    final s2 = makeSource('s2', durationMs: 30000);
    final s3 = makeSource('s3', durationMs: 15000);
    final storage = _MemoryWorkbenchStorage(
      loadEditorDelay: const Duration(milliseconds: 60),
    )..editor = const EditorWorkbenchData(
      selectedSourceIds: ['s1', 's2'],
      ranges: {
        's1': (startMs: 1000, endMs: 5000),
        's2': (startMs: 0, endMs: 30000),
      },
    );
    final container = ProviderContainer(
      overrides: [
        workbenchStorageProvider.overrideWithValue(storage),
        audioLibraryProvider.overrideWith(
          () => _DelayedLibrary(
            [s1, s2, s3],
            delay: const Duration(milliseconds: 20),
          ),
        ),
        previewPlayerServiceProvider.overrideWithValue(
          _FakePreviewPlayer(),
        ),
        splicePlayerProvider.overrideWithValue(_FakePreviewPlayer()),
        mainTrackPlayerProvider.overrideWithValue(_FakeTimelinePlayer()),
      ],
    );
    addTearDown(container.dispose);

    // 触发 editorProvider 构建，随后等音频库异步恢复完成（会重建 editorProvider）
    container.read(editorProvider);
    await waitFor(() {
      final state = container.read(editorProvider);
      final library = container.read(audioLibraryProvider);
      return library.restored && state.selectedSourceIds.length == 2;
    });
    final restored = container.read(editorProvider);
    expect(restored.selectedSourceIds, ['s1', 's2']);
    expect(restored.rangeOf('s1'), (startMs: 1000, endMs: 5000));
    expect(restored.rangeOf('s2'), (startMs: 0, endMs: 30000));

    // 重建之后继续操作必须仍能写入 editor.json
    await container.read(editorProvider.notifier).toggleSubTrack('s3');
    await waitFor(() => storage.editor?.selectedSourceIds.length == 3);
    expect(storage.editorSaves, greaterThan(0));
    expect(storage.editor!.selectedSourceIds, ['s1', 's2', 's3']);
  });

  test('副轨道选区多次调整防抖写入，flush 立即落盘', () async {
    final s1 = makeSource('s1', durationMs: 20000);
    final storage = _MemoryWorkbenchStorage();
    final container = ProviderContainer(
      overrides: [
        workbenchStorageProvider.overrideWithValue(storage),
        audioLibraryProvider.overrideWith(() => _FakeLibrary([s1])),
        previewPlayerServiceProvider.overrideWithValue(_FakePreviewPlayer()),
        splicePlayerProvider.overrideWithValue(_FakePreviewPlayer()),
        mainTrackPlayerProvider.overrideWithValue(_FakeTimelinePlayer()),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(editorProvider.notifier);
    await notifier.toggleSubTrack('s1');
    await waitFor(() => storage.editorSaves == 1);

    notifier.setSubTrackRange('s1', startMs: 1000, endMs: 5000);
    notifier.setSubTrackRange('s1', startMs: 2000, endMs: 6000);
    notifier.setSubTrackRange('s1', startMs: 3000, endMs: 7000);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(storage.editorSaves, 1);

    await waitFor(() => storage.editorSaves == 2);
    expect(storage.editor!.ranges['s1'], (startMs: 3000, endMs: 7000));

    notifier.setSubTrackRange('s1', startMs: 4000, endMs: 8000);
    await notifier.flush();
    expect(storage.editorSaves, 3);
    expect(storage.editor!.ranges['s1'], (startMs: 4000, endMs: 8000));
  });

  test('主轨道滑块调参防抖写入，flush 立即落盘', () async {
    final storage = _MemoryWorkbenchStorage();
    final container = makeSpliceContainer(storage);
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);
    final clipId = notifier.addClip(
      source: makeSource('s_a'),
      startMs: 0,
      endMs: 4000,
    );
    await waitFor(() => storage.spliceSaves == 1);

    for (var i = 1; i <= 10; i++) {
      notifier.updateClipParams(clipId, volume: i / 10);
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(storage.spliceSaves, 1);

    await waitFor(() => storage.spliceSaves == 2);
    expect(storage.splice!.clips.single.volume, closeTo(1.0, 1e-9));

    notifier.updateClipParams(clipId, volume: 0.3);
    await notifier.flush();
    expect(storage.spliceSaves, 3);
    expect(storage.splice!.clips.single.volume, closeTo(0.3, 1e-9));
  });
}
