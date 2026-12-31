/// 统一异常体系（对应需求文档 2.2 节 core/errors、F-15 异常处理）
library;

/// 应用异常基类，携带面向用户的中文提示
abstract class AppException implements Exception {
  final String message;
  const AppException(this.message);

  @override
  String toString() => message;
}

/// 不支持的音频格式 / 损坏文件（F-02、TC-03）
class UnsupportedAudioException extends AppException {
  const UnsupportedAudioException([super.message = '不支持的音频格式或文件已损坏']);
}

/// 音频时长超出允许范围（文档 2.5 节 ffprobe 校验）
class InvalidDurationException extends AppException {
  const InvalidDurationException([super.message = '音频时长不符合要求']);
}

/// 裁剪片段或拼接队列约束校验失败（F-06 / F-07）
class InvalidClipException extends AppException {
  const InvalidClipException([super.message = '裁剪片段不符合要求']);
}

/// 磁盘空间不足（F-15）
class InsufficientStorageException extends AppException {
  const InsufficientStorageException([super.message = '手机存储空间不足，请清理后重试']);
}

/// 用户主动取消导出（F-12）
class ExportCancelledException extends AppException {
  const ExportCancelledException([super.message = '已取消导出']);
}

/// 音频引擎执行失败（探测/波形/拼接/编码）
class AudioEngineException extends AppException {
  final int? exitCode;
  const AudioEngineException(super.message, {this.exitCode});
}

/// 导入失败（文件路径不可读、授权过期等，文档 2.7 节避坑规范 1）
class FileImportException extends AppException {
  const FileImportException([super.message = '无法读取所选音频文件']);
}

/// 保存或分享失败
class FileExportException extends AppException {
  const FileExportException([super.message = '保存或分享失败']);
}
