// M3 AudioClip 领域校验单测（F-06 / F-04）
import 'package:audioclipper/core/constants/audio_constants.dart';
import 'package:audioclipper/core/errors/app_exception.dart';
import 'package:audioclipper/domain/models/audio_clip.dart';
import 'package:audioclipper/domain/models/audio_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const source = AudioSource(
    id: 'src_a',
    originalName: 'song.mp3',
    cachedPath: '/tmp/src_a.mp3',
    durationMs: 30000,
    sampleRate: 44100,
    channels: 2,
    peaks: [0.1, 0.9],
  );

  test('合法区间构造 AudioClip 且只保存 sourceId', () {
    final clip = AudioClip.fromSource(
      clipId: 'c1',
      source: source,
      startMs: 15000,
      endMs: 25000,
    );
    expect(clip.clipId, 'c1');
    expect(clip.sourceId, 'src_a');
    expect(clip.startMs, 15000);
    expect(clip.endMs, 25000);
    expect(clip.durationMs, 10000);
  });

  test('起点为负或终点超出音频时长时抛 InvalidDurationException', () {
    expect(
      () => AudioClip.fromSource(
        clipId: 'c1',
        source: source,
        startMs: -1,
        endMs: 10000,
      ),
      throwsA(isA<InvalidDurationException>()),
    );
    expect(
      () => AudioClip.fromSource(
        clipId: 'c1',
        source: source,
        startMs: 10000,
        endMs: 30001,
      ),
      throwsA(isA<InvalidDurationException>()),
    );
  });

  test('区间小于 500ms 时抛 InvalidDurationException', () {
    expect(
      () => AudioClip.fromSource(
        clipId: 'c1',
        source: source,
        startMs: 1000,
        endMs: 1000 + kMinClipDurationMs - 1,
      ),
      throwsA(isA<InvalidDurationException>()),
    );
    expect(
      AudioClip.fromSource(
        clipId: 'c1',
        source: source,
        startMs: 1000,
        endMs: 1000 + kMinClipDurationMs,
      ).durationMs,
      kMinClipDurationMs,
    );
  });

  test('音量与淡入淡出默认符合防爆音规范，并可自定义', () {
    final clip = AudioClip.fromSource(
      clipId: 'c1',
      source: source,
      startMs: 1000,
      endMs: 5000,
    );
    expect(clip.volume, kDefaultClipVolume);
    expect(clip.fadeInMs, kDefaultFadeDurationMs);
    expect(clip.fadeOutMs, kDefaultFadeDurationMs);

    final custom = clip.copyWith(volume: 1.5, fadeInMs: 40, fadeOutMs: 30);
    expect(custom.volume, 1.5);
    expect(custom.fadeInMs, 40);
    expect(custom.fadeOutMs, 30);
  });

  test('音量越界或淡入淡出超过上限/片段时长时抛 InvalidClipException', () {
    expect(
      () => AudioClip.fromSource(
        clipId: 'c1',
        source: source,
        startMs: 1000,
        endMs: 5000,
        volume: 2.5,
      ),
      throwsA(isA<InvalidClipException>()),
    );
    expect(
      () => AudioClip.fromSource(
        clipId: 'c1',
        source: source,
        startMs: 1000,
        endMs: 5000,
        fadeInMs: kMaxClipFadeMs + 1,
      ),
      throwsA(isA<InvalidClipException>()),
    );
    expect(
      () => AudioClip.fromSource(
        clipId: 'c1',
        source: source,
        startMs: 1000,
        endMs: 1500,
        fadeInMs: 300,
        fadeOutMs: 300,
      ),
      throwsA(isA<InvalidClipException>()),
    );
  });

  test('淡入淡出上限为 5 秒，超过上限或总长超过片段时长仍被拦截', () {
    expect(kMaxClipFadeMs, 5000);
    final ok = AudioClip.fromSource(
      clipId: 'c1',
      source: source,
      startMs: 0,
      endMs: 20000,
      fadeInMs: 5000,
      fadeOutMs: 5000,
    );
    expect(ok.fadeInMs, 5000);
    expect(ok.fadeOutMs, 5000);
    expect(
      () => AudioClip.fromSource(
        clipId: 'c1',
        source: source,
        startMs: 0,
        endMs: 20000,
        fadeInMs: kMaxClipFadeMs + 1,
      ),
      throwsA(isA<InvalidClipException>()),
    );
    // 片段只有 8 秒时，淡入 5s + 淡出 5s 超过片段时长仍非法
    expect(
      () => AudioClip.fromSource(
        clipId: 'c1',
        source: source,
        startMs: 0,
        endMs: 8000,
        fadeInMs: 5000,
        fadeOutMs: 5000,
      ),
      throwsA(isA<InvalidClipException>()),
    );
  });
}
