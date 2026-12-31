// 主轨道时间轴位置与片段映射单测
import 'package:audioclipper/core/utils/clip_timeline.dart';
import 'package:audioclipper/domain/models/audio_clip.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final clips = [
    const AudioClip(clipId: 'c1', sourceId: 's1', startMs: 0, endMs: 2000),
    const AudioClip(clipId: 'c2', sourceId: 's2', startMs: 1000, endMs: 4000),
    const AudioClip(clipId: 'c3', sourceId: 's1', startMs: 5000, endMs: 6500),
  ];

  test('clipTimelineRanges 按片段顺序给出绝对起止毫秒', () {
    expect(clipTimelineRanges(clips), [
      (clipId: 'c1', startMs: 0, endMs: 2000),
      (clipId: 'c2', startMs: 2000, endMs: 5000),
      (clipId: 'c3', startMs: 5000, endMs: 6500),
    ]);
  });

  test('clipAtPosition 根据时间轴位置定位当前片段', () {
    expect(clipAtPosition(clips, 0)?.clipId, 'c1');
    expect(clipAtPosition(clips, 1999)?.clipId, 'c1');
    expect(clipAtPosition(clips, 2000)?.clipId, 'c2');
    expect(clipAtPosition(clips, 4999)?.clipId, 'c2');
    expect(clipAtPosition(clips, 5000)?.clipId, 'c3');
    expect(clipAtPosition(clips, 6499)?.clipId, 'c3');
    expect(clipAtPosition(clips, 6500), isNull);
    expect(clipAtPosition(clips, -1), isNull);
  });

  test('左右边缘自动滚动按距离平滑加速，中间区域不滚动', () {
    const width = 360.0;
    expect(timelineAutoScrollDelta(localDx: 180, viewportWidth: width), isNull);
    // 左边缘越靠左，负向滚动越快
    final slowLeft = timelineAutoScrollDelta(
      localDx: 60,
      viewportWidth: width,
    )!;
    final fastLeft = timelineAutoScrollDelta(
      localDx: 0,
      viewportWidth: width,
    )!;
    expect(slowLeft, lessThan(0));
    expect(fastLeft, lessThan(slowLeft));
    // 右边缘越靠右，正向滚动越快
    final slowRight = timelineAutoScrollDelta(
      localDx: width - 60,
      viewportWidth: width,
    )!;
    final fastRight = timelineAutoScrollDelta(
      localDx: width,
      viewportWidth: width,
    )!;
    expect(slowRight, greaterThan(0));
    expect(fastRight, greaterThan(slowRight));
  });

  test('拖动第 10 段到左侧边缘时落点可逐步回到第 1 段', () {
    final ten = List.generate(
      10,
      (i) => AudioClip(
        clipId: 'c$i',
        sourceId: 's',
        startMs: 0,
        endMs: 2000 + i * 1000,
      ),
    );
    final totalWidth = ten.fold<double>(
      2,
      (sum, clip) => sum + timelineSegmentWidth(clip) + 4,
    );
    // 模拟指针停在可视区左边缘，滚动偏移逐帧向左递减
    var offset = totalWidth - 360;
    var target = 9;
    for (var frame = 0; frame < 200 && offset > 0; frame++) {
      final delta = timelineAutoScrollDelta(
        localDx: 8,
        viewportWidth: 360,
      )!;
      offset = (offset + delta).clamp(0.0, totalWidth - 360);
      target = timelineDropIndex(clips: ten, contentX: 8 + offset);
    }
    expect(offset, 0);
    expect(target, 0);
  });
}
