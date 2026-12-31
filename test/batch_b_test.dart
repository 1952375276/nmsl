// 批次 B 单测：B1 分段波形合并/缓存、B2 段内删除中间段、B3 变速变调、B4 人声清理
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioclipper/app/theme.dart';
import 'package:audioclipper/core/errors/app_exception.dart';
import 'package:audioclipper/core/utils/audio_filters.dart';
import 'package:audioclipper/core/utils/clip_timeline.dart';
import 'package:audioclipper/core/utils/waveform_peaks.dart';
import 'package:audioclipper/domain/models/audio_clip.dart';
import 'package:audioclipper/domain/models/audio_source.dart';
import 'package:audioclipper/features/editor/widgets/clip_edit_panel.dart';
import 'package:audioclipper/features/splice/splice_provider.dart';
import 'package:audioclipper/infrastructure/player/clip_preview_render_service.dart';
import 'package:audioclipper/infrastructure/player/preview_player_service.dart';
import 'package:audioclipper/infrastructure/player/timeline_preview_service.dart';
import 'package:audioclipper/infrastructure/storage/waveform_cache.dart';
import 'package:audioclipper/infrastructure/storage/workbench_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayer implements PreviewPlayerController {
  final _controller = StreamController<PreviewPlayerSnapshot>.broadcast();
  String? lastPath;
  int? lastStartMs;
  int? lastEndMs;
  @override
  Stream<PreviewPlayerSnapshot> get snapshotStream => _controller.stream;
  @override
  PreviewPlayerSnapshot snapshot = const PreviewPlayerSnapshot();
  @override
  Future<void> play(String path, {required int startMs, required int endMs}) async {
    lastPath = path;
    lastStartMs = startMs;
    lastEndMs = endMs;
  }
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seekTo(int positionMs) async {}
  @override
  void scheduleRangeUpdate({required String path, required int startMs, required int endMs}) {}
  @override
  Future<void> dispose() async => _controller.close();
}

class _FakeTimelinePlayer implements TimelinePlayerController {
  final _controller = StreamController<TimelinePlayerSnapshot>.broadcast();
  @override
  Stream<TimelinePlayerSnapshot> get snapshotStream => _controller.stream;
  @override
  TimelinePlayerSnapshot snapshot = const TimelinePlayerSnapshot();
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

class _MemoryWorkbenchStorage implements WorkbenchStorage {
  SpliceWorkbenchData? splice;
  @override
  Future<SpliceWorkbenchData?> loadSplice() async => splice;
  @override
  Future<void> saveSplice(SpliceWorkbenchData data) async {
    splice = SpliceWorkbenchData(clips: List.of(data.clips), sources: List.of(data.sources));
  }
  @override
  Future<EditorWorkbenchData?> loadEditor() async => null;
  @override
  Future<void> saveEditor(EditorWorkbenchData data) async {}
}

class _FakePreviewRender implements ClipPreviewRenderService {
  int calls = 0;
  AudioClip? lastClip;
  @override
  Future<String> render(AudioClip clip, AudioSource source) async {
    calls++;
    lastClip = clip;
    return '/tmp/rendered_preview.m4a';
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('audioclipper_batch_b_');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  AudioSource makeSource(String id, {String name = 'voice.wav'}) => AudioSource(
        id: id,
        originalName: name,
        cachedPath: '${tempDir.path}/$id.wav',
        durationMs: 20000,
        sampleRate: 44100,
        channels: 1,
        peaks: const [0.1, 0.6, 0.3, 0.9],
      );

  ProviderContainer makeSpliceContainer({
    _FakePlayer? player,
    _FakePreviewRender? previewRender,
    _MemoryWorkbenchStorage? storage,
  }) =>
      ProviderContainer(
        overrides: [
          splicePlayerProvider.overrideWithValue(player ?? _FakePlayer()),
          mainTrackPlayerProvider.overrideWithValue(_FakeTimelinePlayer()),
          workbenchStorageProvider.overrideWithValue(
            storage ?? _MemoryWorkbenchStorage(),
          ),
          clipPreviewRenderServiceProvider.overrideWithValue(
            previewRender ?? _FakePreviewRender(),
          ),
        ],
      );

  group('B1 分段波形与缓存', () {
    test('mergeSegmentPeaks 按时间比例合并多窗口峰值且无断层', () {
      final merged = mergeSegmentPeaks(
        [
          (startMs: 0, endMs: 500, peaks: [0.2, 0.4]),
          (startMs: 500, endMs: 1000, peaks: [0.8, 0.6]),
        ],
        1000,
        4,
      );
      expect(merged, [0.2, 0.4, 0.8, 0.6]);

      final single = mergeSegmentPeaks(
        [(startMs: 0, endMs: 1000, peaks: [0.5])],
        1000,
        4,
      );
      expect(single, [0.5, 0.5, 0.5, 0.5]);
    });

    test('downsamplePeaks 取桶内最大值并支持升采样插值', () {
      expect(downsamplePeaks([0.1, 0.9, 0.2, 0.8], 2), [0.9, 0.8]);
      final up = downsamplePeaks([0.0, 1.0], 3);
      expect(up.length, 3);
      expect(up.first, 0.0);
      expect(up[1], closeTo(0.5, 0.001));
      expect(up.last, 1.0);
    });

    test('WaveformCache 读写命中、降采样与文件变化失效', () async {
      final cache = WaveformCache(baseDirProvider: () async => tempDir);
      final audio = File('${tempDir.path}/a.wav');
      await audio.writeAsBytes(List.filled(64, 1));
      final peaks = List.generate(8, (i) => i / 7);

      expect(await cache.load(audio.path, barCount: 8), isNull);
      await cache.save(audio.path, peaks);

      final loaded = await cache.load(audio.path, barCount: 4);
      expect(loaded, isNotNull);
      expect(loaded!.length, 4);
      final exact = await cache.load(audio.path, barCount: 8);
      expect(exact, isNotNull);
      expect(exact![0], closeTo(0.0, 0.001));
      expect(exact.last, closeTo(1.0, 0.001));

      // 修改源文件内容/时间后缓存键失效
      await audio.writeAsBytes(List.filled(128, 2));
      expect(await cache.load(audio.path, barCount: 8), isNull);
    });
  });

  group('B2 段内删除中间一段', () {
    test('中间区间拆分为前后两段，保留参数并支持一步撤销', () async {
      final storage = _MemoryWorkbenchStorage();
      final container = makeSpliceContainer(storage: storage);
      addTearDown(container.dispose);
      final notifier = container.read(spliceProvider.notifier);
      final source = makeSource('s1');
      final clipId = notifier.addClip(
        source: source,
        startMs: 1000,
        endMs: 11000,
        volume: 0.8,
        fadeInMs: 100,
        fadeOutMs: 200,
        speed: 1.5,
        pitchSemitones: 2,
        voiceCleanup: VoiceCleanupLevel.light,
      );

      final rightId = await notifier.splitDeleteMiddle(
        clipId,
        deleteStartMs: 4000,
        deleteEndMs: 7000,
      );
      expect(rightId, isNotNull);
      final clips = container.read(spliceProvider).clips;
      expect(clips, hasLength(2));
      expect(clips[0].clipId, clipId);
      expect(clips[0].startMs, 1000);
      expect(clips[0].endMs, 4000);
      expect(clips[1].clipId, rightId);
      expect(clips[1].startMs, 7000);
      expect(clips[1].endMs, 11000);
      for (final clip in clips) {
        expect(clip.volume, 0.8);
        expect(clip.fadeInMs, 100);
        expect(clip.fadeOutMs, 200);
        expect(clip.speed, 1.5);
        expect(clip.pitchSemitones, 2);
        expect(clip.voiceCleanup, VoiceCleanupLevel.light);
      }

      await notifier.undo();
      final restored = container.read(spliceProvider).clips;
      expect(restored, hasLength(1));
      expect(restored.single.startMs, 1000);
      expect(restored.single.endMs, 11000);
    });

    test('删除头部/尾部转为裁剪边界，全删与过短区间被拒绝', () async {
      final container = makeSpliceContainer();
      addTearDown(container.dispose);
      final notifier = container.read(spliceProvider.notifier);
      final clipId = notifier.addClip(
        source: makeSource('s1'),
        startMs: 1000,
        endMs: 11000,
      );

      final added = await notifier.splitDeleteMiddle(
        clipId,
        deleteStartMs: 9000,
        deleteEndMs: 11000,
      );
      expect(added, isNull);
      expect(container.read(spliceProvider).clips.single.endMs, 9000);

      expect(
        () => notifier.splitDeleteMiddle(
          clipId,
          deleteStartMs: 1000,
          deleteEndMs: 9000,
        ),
        throwsA(isA<InvalidClipException>()),
      );
      expect(
        () => notifier.splitDeleteMiddle(
          clipId,
          deleteStartMs: 1000,
          deleteEndMs: 8800,
        ),
        throwsA(isA<InvalidClipException>()),
      );
    });
  });

  group('B3 变速与变调', () {
    test('AudioClip 有效时长、校验与 JSON 序列化', () {
      final source = makeSource('s1');
      final clip = AudioClip.fromSource(
        clipId: 'c1',
        source: source,
        startMs: 0,
        endMs: 8000,
        speed: 2.0,
        pitchSemitones: 5,
        voiceCleanup: VoiceCleanupLevel.strong,
        fadeInMs: 100,
        fadeOutMs: 100,
      );
      expect(clip.sourceDurationMs, 8000);
      expect(clip.durationMs, 4000);
      expect(clip.hasAudioEffects, isTrue);
      expect(clip.pitchRatio, closeTo(1.3348, 0.001));

      final decoded = AudioClip.tryFromJson(
        jsonDecode(jsonEncode(clip.toJson())),
      );
      expect(decoded, isNotNull);
      expect(decoded!.speed, 2.0);
      expect(decoded.pitchSemitones, 5);
      expect(decoded.voiceCleanup, VoiceCleanupLevel.strong);
      expect(decoded.durationMs, 4000);

      // 旧数据无新字段时使用默认值
      final legacy = AudioClip.tryFromJson({
        'clipId': 'c2',
        'sourceId': 's1',
        'startMs': 0,
        'endMs': 3000,
      });
      expect(legacy!.speed, 1.0);
      expect(legacy.pitchSemitones, 0);
      expect(legacy.voiceCleanup, VoiceCleanupLevel.off);
      expect(legacy.durationMs, 3000);

      expect(
        () => AudioClip.fromSource(
          clipId: 'bad',
          source: source,
          startMs: 0,
          endMs: 1000,
          speed: 3.0,
        ),
        throwsA(isA<InvalidClipException>()),
      );
      expect(
        () => AudioClip.fromSource(
          clipId: 'bad2',
          source: source,
          startMs: 0,
          endMs: 1000,
          pitchSemitones: 20,
        ),
        throwsA(isA<InvalidClipException>()),
      );
    });

    test('滤镜链包含 atempo/asetrate 补偿且淡出按变速后时长定位', () {
      final clip = AudioClip(
        clipId: 'c1',
        sourceId: 's1',
        startMs: 0,
        endMs: 8000,
        speed: 2.0,
        pitchSemitones: 12,
        fadeInMs: 100,
        fadeOutMs: 200,
      );
      final chain = buildClipFilters(clip);
      final joined = chain.join(',');
      expect(joined, contains('asetrate=88200'));
      expect(joined, contains('atempo=0.5'));
      expect(joined, contains('atempo=2'));
      // 输出时长 4s，淡出从 3.8s 开始
      expect(joined, contains('afade=t=out:st=3.800:d=0.200'));

      final plain = AudioClip(
        clipId: 'c2',
        sourceId: 's1',
        startMs: 0,
        endMs: 2000,
        fadeInMs: 0,
        fadeOutMs: 0,
      );
      expect(buildClipFilters(plain).join(','), isNot(contains('atempo')));
      expect(buildClipFilters(plain).join(','), isNot(contains('asetrate')));
    });

    test('更新变速后自动收缩超长淡入淡出，并同步时间轴签名', () async {
      final container = makeSpliceContainer();
      addTearDown(container.dispose);
      final notifier = container.read(spliceProvider.notifier);
      final source = makeSource('s1');
      final clipId = notifier.addClip(
        source: source,
        startMs: 0,
        endMs: 2000,
        fadeInMs: 400,
        fadeOutMs: 400,
      );
      notifier.updateClipParams(clipId, speed: 2.0);
      final clip = container.read(spliceProvider).clips.single;
      expect(clip.speed, 2.0);
      expect(clip.durationMs, 1000);
      expect(clip.fadeInMs + clip.fadeOutMs, lessThanOrEqualTo(1000));

      final sigA = timelineSignature([clip], [source]);
      final sigB = timelineSignature(
        [clip.copyWith(speed: 1.5)],
        [source],
      );
      expect(sigA, isNot(sigB));

      final peaks = mergeTimelinePeaks([clip], {'s1': source}, barCount: 8);
      expect(peaks, hasLength(8));
    });

    test('启用变速的片段试听走高保真预合成并整段播放', () async {
      final player = _FakePlayer();
      final render = _FakePreviewRender();
      final container = makeSpliceContainer(
        player: player,
        previewRender: render,
      );
      addTearDown(container.dispose);
      final notifier = container.read(spliceProvider.notifier);
      final clipId = notifier.addClip(
        source: makeSource('s1'),
        startMs: 0,
        endMs: 4000,
        speed: 1.5,
      );
      final clip = container.read(spliceProvider).clips.single;
      await notifier.togglePlayClip(clip);
      expect(render.calls, 1);
      expect(render.lastClip?.clipId, clipId);
      expect(player.lastPath, '/tmp/rendered_preview.m4a');
      expect(player.lastStartMs, 0);
      expect(player.lastEndMs, clip.durationMs);

      // 默认参数片段仍直接播放源文件选区，不触发预合成
      final plainId = notifier.addClip(
        source: makeSource('s2'),
        startMs: 500,
        endMs: 2500,
      );
      final plain = container.read(spliceProvider).clips.firstWhere(
            (c) => c.clipId == plainId,
          );
      await notifier.togglePlayClip(plain);
      expect(render.calls, 1);
      expect(player.lastPath, '${tempDir.path}/s2.wav');
      expect(player.lastStartMs, 500);
      expect(player.lastEndMs, 2500);
    });
  });

  group('B4 人声清理预设', () {
    test('轻/强力档输出对应高通、降噪与限幅滤镜，关闭档不含清理滤镜', () {
      const base = AudioClip(
        clipId: 'c',
        sourceId: 's',
        startMs: 0,
        endMs: 3000,
        fadeInMs: 0,
        fadeOutMs: 0,
      );
      final off = buildClipFilters(base).join(',');
      expect(off, isNot(contains('highpass')));
      expect(off, isNot(contains('afftdn')));
      expect(off, isNot(contains('alimiter')));

      final light = buildClipFilters(
        base.copyWith(voiceCleanup: VoiceCleanupLevel.light),
      ).join(',');
      expect(light, contains('highpass=f=80'));
      expect(light, contains('afftdn=nf=-25'));
      expect(light, contains('alimiter=limit=0.95'));

      final strong = buildClipFilters(
        base.copyWith(voiceCleanup: VoiceCleanupLevel.strong),
      ).join(',');
      expect(strong, contains('highpass=f=100'));
      expect(strong, contains('afftdn=nf=-30'));
      expect(strong, contains('dynaudnorm=f=150:g=15'));
    });

    test('切换人声清理档位写入片段并随撤销恢复', () async {
      final container = makeSpliceContainer();
      addTearDown(container.dispose);
      final notifier = container.read(spliceProvider.notifier);
      final clipId = notifier.addClip(
        source: makeSource('s1'),
        startMs: 0,
        endMs: 3000,
      );
      notifier.updateClipParams(clipId, voiceCleanup: VoiceCleanupLevel.strong);
      expect(
        container.read(spliceProvider).clips.single.voiceCleanup,
        VoiceCleanupLevel.strong,
      );
      await notifier.undo();
      expect(
        container.read(spliceProvider).clips.single.voiceCleanup,
        VoiceCleanupLevel.off,
      );
    });

    testWidgets('片段编辑框展示变速/变调/人声清理与删除中段入口', (tester) async {
      final player = _FakePlayer();
      final container = makeSpliceContainer(player: player);
      addTearDown(container.dispose);
      final source = makeSource('s1');
      container.read(spliceProvider.notifier).addClip(
            source: source,
            startMs: 1000,
            endMs: 9000,
          );
      final clipId = container.read(spliceProvider).clips.single.clipId;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ClipEditSheetContent(clipId: clipId),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('变速 1.00x'), findsOneWidget);
      expect(find.textContaining('变调 +0 半音'), findsOneWidget);
      expect(find.text('人声清理'), findsOneWidget);
      expect(find.byKey(const ValueKey('split_delete_button')), findsOneWidget);

      final lightChip = find.byKey(const ValueKey('voice_cleanup_light'));
      await tester.ensureVisible(lightChip);
      await tester.pumpAndSettle();
      await tester.tap(lightChip);
      await tester.pump();
      expect(
        container.read(spliceProvider).clips.single.voiceCleanup,
        VoiceCleanupLevel.light,
      );

      final splitButton = find.byKey(const ValueKey('split_delete_button'));
      await tester.ensureVisible(splitButton);
      await tester.pumpAndSettle();
      await tester.tap(splitButton);
      await tester.pumpAndSettle();
      expect(container.read(spliceProvider).clips, hasLength(2));
    });
  });
}
