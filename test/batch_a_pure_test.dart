// 批次 A 纯 Dart 工具单测：撤销栈、智能命名、导出错误分类、中断标记
import 'dart:io';

import 'package:audioclipper/core/utils/export_error_message.dart';
import 'package:audioclipper/core/utils/export_name_suggestion.dart';
import 'package:audioclipper/core/utils/undo_redo_stack.dart';
import 'package:audioclipper/domain/models/audio_clip.dart';
import 'package:audioclipper/domain/models/audio_source.dart';
import 'package:audioclipper/infrastructure/storage/export_progress_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('UndoRedoStack', () {
    test('记录、撤销、重做与分支清空', () {
      final stack = UndoRedoStack<String>(limit: 3);
      expect(stack.canUndo, isFalse);
      expect(stack.canRedo, isFalse);

      stack.record('a');
      stack.record('b');
      stack.record('c');
      expect(stack.undoCount, 3);

      expect(stack.undo('c'), 'c');
      expect(stack.undo('b'), 'b');
      expect(stack.canRedo, isTrue);
      expect(stack.redo('b'), 'b');
      expect(stack.canUndo, isTrue);

      // 撤销后再产生新操作，清空重做栈
      stack.undo('b');
      stack.record('d');
      expect(stack.canRedo, isFalse);
      expect(stack.undo('d'), 'd');
    });

    test('同一 key 在合并窗口内连续拖动只保留最早快照', () {
      final stack = UndoRedoStack<int>(coalesceWindow: const Duration(seconds: 1));
      final t0 = DateTime(2026, 12, 31, 10, 0);
      stack.record(0, key: 'slider:1', now: t0);
      stack.record(1, key: 'slider:1', now: t0.add(const Duration(milliseconds: 100)));
      stack.record(2, key: 'slider:1', now: t0.add(const Duration(milliseconds: 200)));
      expect(stack.undoCount, 1);
      expect(stack.undo(3), 0);

      // 超出窗口后视为新事务
      stack.record(0, key: 'slider:1', now: t0);
      stack.record(1, key: 'slider:1', now: t0.add(const Duration(seconds: 2)));
      expect(stack.undoCount, 2);
    });

    test('撤销步数受上限约束', () {
      final stack = UndoRedoStack<int>(limit: 2);
      for (var i = 0; i < 5; i++) {
        stack.record(i);
      }
      expect(stack.undoCount, 2);
      expect(stack.undo(5), 4);
      expect(stack.undo(4), 3);
      expect(stack.canUndo, isFalse);
    });
  });

  group('suggestExportName', () {
    AudioSource source(String id, String name) => AudioSource(
          id: id,
          originalName: name,
          cachedPath: '/tmp/$id.wav',
          durationMs: 20000,
          sampleRate: 44100,
          channels: 1,
          peaks: const [0.5],
        );

    final now = DateTime(2026, 12, 31, 15, 30);
    final s1 = source('s1', '会议录音.wav');
    final s2 = source('s2', '片头音乐.mp3');
    AudioClip clip(String id, String sourceId) => AudioClip(
          clipId: id,
          sourceId: sourceId,
          startMs: 0,
          endMs: 3000,
        );

    test('单源单段为 源文件名_拼接日期', () {
      expect(
        suggestExportName([clip('c1', 's1')], {'s1': s1}, now: now),
        '会议录音_20261231',
      );
    });

    test('多段或多源带拼接标识', () {
      expect(
        suggestExportName(
          [clip('c1', 's1'), clip('c2', 's1')],
          {'s1': s1},
          now: now,
        ),
        '会议录音_拼接_20261231',
      );
      expect(
        suggestExportName(
          [clip('c1', 's1'), clip('c2', 's2')],
          {'s1': s1, 's2': s2},
          now: now,
        ),
        '会议录音_拼接_20261231',
      );
    });

    test('当天重复导出追加 v2/v3 并清洗非法字符', () {
      expect(
        suggestExportName(
          [clip('c1', 's1')],
          {'s1': s1},
          now: now,
          existingSameDayCount: 1,
        ),
        '会议录音_20261231_v2',
      );
      final illegal = source('s3', 'a/b:c?.wav');
      expect(
        suggestExportName([clip('c3', 's3')], {'s3': illegal}, now: now),
        'a_b_c__20261231',
      );
      expect(suggestExportName(const [], const {}, now: now), '音频剪辑');
    });
  });

  group('classifyExportFailure', () {
    test('识别磁盘不足、权限不足与源文件失效', () {
      final storage = classifyExportFailure(
        const FileSystemException('No space left on device'),
      );
      expect(storage.reason, contains('存储空间不足'));
      expect(storage.retryable, isTrue);

      final permission = classifyExportFailure(
        const FileSystemException('Permission denied'),
      );
      expect(permission.reason, contains('写入权限'));
      expect(permission.retryable, isTrue);

      final missing = classifyExportFailure(Exception('源文件不存在'));
      expect(missing.reason, contains('源文件已失效'));
      expect(missing.retryable, isFalse);
    });
  });

  test('InterruptedExportInfo JSON 往返与损坏容错', () {
    final info = InterruptedExportInfo(
      name: 'demo.mp3',
      progress: 0.42,
      startedAtMs: 1767000000000,
    );
    final decoded = InterruptedExportInfo.tryFromJson(
      // ignore: avoid_dynamic_calls
      (info.toJson()),
    );
    expect(decoded, isNotNull);
    expect(decoded!.name, 'demo.mp3');
    expect(decoded.progress, closeTo(0.42, 0.001));
    expect(InterruptedExportInfo.tryFromJson({'name': 'x'}), isNull);
  });
}
