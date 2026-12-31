/// 导出保存与系统分享服务骨架（对应需求文档 2.3 / 4.1 节、F-13 / F-14）
///
/// 技术要点：
/// - Android 10~15：原生 MethodChannel 通过 MediaStore 写入公开 Music/AudioClipper
///   目录，无需存储权限（文档 4.1 节，约 80 行原生代码）
/// - iOS：保存至应用共享文件目录（Info.plist UIFileSharingEnabled=true），用户可在「文件」App 找到
/// - share_plus 拉起系统原生分享面板（微信、QQ、AirDrop、邮件等）
library;

class FileExportService {
  // TODO: Android MethodChannel('audioclipper/media_store') 保存至 Music/AudioClipper
  // TODO: iOS 保存至应用文档目录并刷新文件共享可见性
  // TODO: Future<void> shareAudio(String filePath) => Share.shareXFiles([XFile(filePath)])
}
