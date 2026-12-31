/// 已导出作品模型（本地持久化记录，用于「导出」Tab 展示与管理）
///
/// 纯 Dart，可 JSON 序列化；记录保留应用内副本路径、音乐库位置与 URI，
/// 支持分享、另存到、打开目录、删除。
library;

import 'export_config.dart';

class ExportedWork {
  final String id;

  /// 导出文件名（含扩展名）
  final String fileName;

  /// 应用内持久副本路径（`Documents/AudioClipper/<文件名>`）
  final String appPath;

  /// 公开音乐库 / 文件 App 位置显示名（如 Music/AudioClipper/xxx.mp3）
  final String? libraryLocation;

  /// 音乐库 URI（Android MediaStore content://，用于删除音乐库条目）
  final String? libraryUri;

  /// 用户通过「另存到…」选定的位置显示名
  final String? savedDestinationName;
  final ExportFormat format;
  final ExportBitrate bitrate;
  final int durationMs;
  final int sizeBytes;
  final int createdAtMs;

  const ExportedWork({
    required this.id,
    required this.fileName,
    required this.appPath,
    this.libraryLocation,
    this.libraryUri,
    this.savedDestinationName,
    required this.format,
    required this.bitrate,
    required this.durationMs,
    required this.sizeBytes,
    required this.createdAtMs,
  });

  String get formatLabel => format.name.toUpperCase();

  ExportedWork copyWith({
    String? savedDestinationName,
    String? libraryLocation,
    String? libraryUri,
  }) =>
      ExportedWork(
        id: id,
        fileName: fileName,
        appPath: appPath,
        libraryLocation: libraryLocation ?? this.libraryLocation,
        libraryUri: libraryUri ?? this.libraryUri,
        savedDestinationName: savedDestinationName ?? this.savedDestinationName,
        format: format,
        bitrate: bitrate,
        durationMs: durationMs,
        sizeBytes: sizeBytes,
        createdAtMs: createdAtMs,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'fileName': fileName,
        'appPath': appPath,
        'libraryLocation': libraryLocation,
        'libraryUri': libraryUri,
        'savedDestinationName': savedDestinationName,
        'format': format.name,
        'bitrate': bitrate.value,
        'durationMs': durationMs,
        'sizeBytes': sizeBytes,
        'createdAtMs': createdAtMs,
      };

  static ExportedWork? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final fileName = raw['fileName'];
    final appPath = raw['appPath'];
    final formatName = raw['format'];
    final bitrateKbps = raw['bitrate'];
    final durationMs = raw['durationMs'];
    final sizeBytes = raw['sizeBytes'];
    final createdAtMs = raw['createdAtMs'];
    if (id is! String ||
        fileName is! String ||
        appPath is! String ||
        formatName is! String ||
        bitrateKbps is! num ||
        durationMs is! num ||
        sizeBytes is! num ||
        createdAtMs is! num) {
      return null;
    }
    final format = ExportFormat.values.firstWhere(
      (f) => f.name == formatName,
      orElse: () => ExportFormat.mp3,
    );
    final bitrate = ExportBitrate.values.firstWhere(
      (b) => b.value == bitrateKbps.toInt(),
      orElse: () => ExportBitrate.kbps192,
    );
    return ExportedWork(
      id: id,
      fileName: fileName,
      appPath: appPath,
      libraryLocation: raw['libraryLocation']?.toString(),
      libraryUri: raw['libraryUri']?.toString(),
      savedDestinationName: raw['savedDestinationName']?.toString(),
      format: format,
      bitrate: bitrate,
      durationMs: durationMs.toInt(),
      sizeBytes: sizeBytes.toInt(),
      createdAtMs: createdAtMs.toInt(),
    );
  }
}
