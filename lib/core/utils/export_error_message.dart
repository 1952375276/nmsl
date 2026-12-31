/// 导出失败原因中文分类（纯 Dart，便于单测）
///
/// 把底层 FFmpeg / 文件系统异常转成用户能看懂的处理指引，并标明是否建议一键重试。
library;

import 'dart:io';

import '../core/errors/app_exception.dart';

class ExportFailure {
  const ExportFailure({required this.reason, required this.retryable});

  final String reason;
  final bool retryable;
}

ExportFailure classifyExportFailure(Object error) {
  final text = error.toString().toLowerCase();
  if (error is InsufficientStorageException ||
      text.contains('no space left') ||
      text.contains('enospc') ||
      text.contains('磁盘空间不足') ||
      text.contains('存储空间不足')) {
    return const ExportFailure(
      reason: '手机存储空间不足，清理空间后可点「重试」继续导出',
      retryable: true,
    );
  }
  if (error is FileSystemException ||
      text.contains('permission denied') ||
      text.contains('eacces') ||
      text.contains('read-only file system') ||
      text.contains('权限不足')) {
    return const ExportFailure(
      reason: '没有写入权限或目标目录不可写，请检查保存位置后点「重试」',
      retryable: true,
    );
  }
  if (text.contains('源文件') || text.contains('source') && text.contains('missing')) {
    return const ExportFailure(
      reason: '源文件已失效或被移动，请重新导入音频后再导出',
      retryable: false,
    );
  }
  if (error is AppException) {
    return ExportFailure(
      reason: '${error.message}（可点「重试」）',
      retryable: true,
    );
  }
  if (text.contains('ffmpeg') || text.contains('codec') || text.contains('invalid data')) {
    return const ExportFailure(
      reason: '音频编码失败，可能是文件格式损坏，可换格式或点「重试」',
      retryable: true,
    );
  }
  return ExportFailure(
    reason: '导出失败：$error（可点「重试」）',
    retryable: true,
  );
}
