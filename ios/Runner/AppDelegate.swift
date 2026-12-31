import Flutter
import UIKit
import UserNotifications

private let kExportDestinationChannel = "audioclipper/export_destination"
private let kDeviceStorageChannel = "audioclipper/device_storage"
private let kLicenseChannel = "audioclipper/license"
private let kExportNotificationChannel = "audioclipper/export_notification"

/// 系统「另存到」处理器：通过 UIDocumentPickerViewController(forExporting:)
/// 让用户在「文件」App 中自行选择目标目录（iOS 15+，无需额外存储权限）。
private final class ExportDestinationHandler: NSObject, UIDocumentPickerDelegate {
  private let channel: FlutterMethodChannel
  private var pendingResult: FlutterResult?

  init(channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { return }
      switch call.method {
      case "pickAndSave":
        self.handlePickAndSave(call, result: result)
      case "saveToMusicLibrary":
        self.handleSaveToMusicLibrary(call, result: result)
      case "openDirectory":
        self.handleOpenDirectory(result: result)
      case "deleteFromLibrary":
        // iOS 导出文件为应用 Documents 副本，由 Dart 侧删除；无独立音乐库条目
        result(true)
      case "clearAllLibraryExports":
        // iOS 导出副本位于 Documents/AudioClipper，由 Dart 侧整目录清理
        result(0)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// 打开系统「文件」App（iOS 无公开 API 直达子目录，打开「文件」App 由用户进入『我的 iPhone > Audioclipper > AudioClipper』）
  private func handleOpenDirectory(result: @escaping FlutterResult) {
    guard let url = URL(string: "shareddocuments://") else {
      result(false)
      return
    }
    DispatchQueue.main.async {
      UIApplication.shared.open(url, options: [:]) { success in
        result(success)
      }
    }
  }

  /// iOS：应用 Documents/AudioClipper 已通过 UIFileSharingEnabled 在「文件」App 可见，
  /// 无需复制副本，直接返回可见路径
  private func handleSaveToMusicLibrary(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let sourcePath = args["sourcePath"] as? String,
          FileManager.default.fileExists(atPath: sourcePath) else {
      result(FlutterError(code: "SOURCE_MISSING", message: "Export file not found", details: nil))
      return
    }
    let name = (args["suggestedName"] as? String) ?? "export"
    result([
      "uri": URL(fileURLWithPath: sourcePath).absoluteString,
      "name": "「文件」App/AudioClipper/\(name)",
    ])
  }

  private func handlePickAndSave(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard pendingResult == nil else {
      result(FlutterError(code: "BUSY", message: "Another save dialog is already open", details: nil))
      return
    }
    guard let args = call.arguments as? [String: Any],
          let sourcePath = args["sourcePath"] as? String,
          FileManager.default.fileExists(atPath: sourcePath) else {
      result(FlutterError(code: "SOURCE_MISSING", message: "Export file not found", details: nil))
      return
    }

    pendingResult = result
    let fileURL = URL(fileURLWithPath: sourcePath)
    let picker = UIDocumentPickerViewController(forExporting: [fileURL], asCopy: true)
    picker.delegate = self
    picker.modalPresentationStyle = .pageSheet

    guard let presenter = Self.topViewController() else {
      pendingResult = nil
      result(FlutterError(code: "NO_VIEW_CONTROLLER", message: "Cannot present document picker", details: nil))
      return
    }
    presenter.present(picker, animated: true)
  }

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    for scene in scenes {
      for window in scene.windows where window.isKeyWindow {
        var controller = window.rootViewController
        while let presented = controller?.presentedViewController {
          controller = presented
        }
        return controller
      }
    }
    return nil
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let url = urls.first
    finish(with: url.map { ["uri": $0.absoluteString, "name": $0.lastPathComponent] })
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(with: nil)
  }

  private func finish(with value: [String: String]?) {
    let result = pendingResult
    pendingResult = nil
    result?(value)
  }
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var exportDestinationHandler: ExportDestinationHandler?
  private var deviceStorageChannel: FlutterMethodChannel?
  private var licenseChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// 前台也展示导出完成横幅，便于用户在导出页之外收到结果提醒
  /// （FlutterAppDelegate 已遵循 UNUserNotificationCenterDelegate，此处覆写代理方法）
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .sound])
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let channel = FlutterMethodChannel(
      name: kExportDestinationChannel,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    exportDestinationHandler = ExportDestinationHandler(channel: channel)

    let storageChannel = FlutterMethodChannel(
      name: kDeviceStorageChannel,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    storageChannel.setMethodCallHandler { call, result in
      if call.method == "getFreeDiskSpace" {
        do {
          let attrs = try FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
          if let free = attrs[.systemFreeSize] as? NSNumber {
            result(free.int64Value)
          } else {
            result(Int64(0))
          }
        } catch {
          result(FlutterError(code: "STAT_FAILED", message: error.localizedDescription, details: nil))
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    deviceStorageChannel = storageChannel

    // iOS 不允许 App 自行卸载或跳转卸载页，授权删除后的停用页仅提示用户手动删除
    let licenseChannel = FlutterMethodChannel(
      name: kLicenseChannel,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    licenseChannel.setMethodCallHandler { call, result in
      if call.method == "uninstallApp" {
        result(false)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    self.licenseChannel = licenseChannel

    // iOS 不支持长时后台 FFmpeg 前台服务；仅在导出结束时发送本地完成通知（需用户授权）
    let notificationChannel = FlutterMethodChannel(
      name: kExportNotificationChannel,
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    notificationChannel.setMethodCallHandler { call, result in
      let center = UNUserNotificationCenter.current()
      switch call.method {
      case "requestPermission", "start", "update":
        if call.method == "requestPermission" {
          center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            DispatchQueue.main.async {
              if let error = error {
                result(FlutterError(code: "NOTIFICATION_PERMISSION_FAILED", message: error.localizedDescription, details: nil))
              } else {
                result(granted)
              }
            }
          }
        } else {
          result(nil)
        }
      case "complete":
        let args = call.arguments as? [String: Any] ?? [:]
        let title = args["title"] as? String ?? "音频导出"
        let body = args["body"] as? String ?? ""
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(
          identifier: "audioclipper_export_result",
          content: content,
          trigger: nil
        )
        center.add(request) { error in
          DispatchQueue.main.async {
            if let error = error {
              result(FlutterError(code: "NOTIFICATION_FAILED", message: error.localizedDescription, details: nil))
            } else {
              result(nil)
            }
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
