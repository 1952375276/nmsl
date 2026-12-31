package com.yourcompany.audioclipper

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.StatFs
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

/**
 * 原生保存通道：让用户通过系统 SAF（ACTION_CREATE_DOCUMENT）自行选择导出位置。
 * 无需申请存储权限；文件先由 FFmpeg 导出到应用私有临时目录，再复制到用户选定的 URI。
 */
class MainActivity : FlutterActivity() {
  companion object {
    private const val CHANNEL_NAME = "audioclipper/export_destination"
    private const val STORAGE_CHANNEL_NAME = "audioclipper/device_storage"
    private const val LICENSE_CHANNEL_NAME = "audioclipper/license"
    private const val UPDATE_CHANNEL_NAME = "audioclipper/app_update"
    private const val EXPORT_NOTIFICATION_CHANNEL_NAME = "audioclipper/export_notification"
    private const val REQUEST_CREATE_DOCUMENT = 7301
    private const val REQUEST_POST_NOTIFICATIONS = 7302
    private const val MUSIC_FOLDER = "AudioClipper"
  }

  private var pendingResult: MethodChannel.Result? = null
  private var pendingSourcePath: String? = null
  private var pendingNotificationResult: MethodChannel.Result? = null

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
      .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
        when (call.method) {
          "pickAndSave" -> handlePickAndSave(call, result)
          "saveToMusicLibrary" -> handleSaveToMusicLibrary(call, result)
          "openDirectory" -> handleOpenDirectory(call, result)
          "deleteFromLibrary" -> handleDeleteFromLibrary(call, result)
          "clearAllLibraryExports" -> handleClearAllLibraryExports(result)
          else -> result.notImplemented()
        }
      }
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, STORAGE_CHANNEL_NAME)
      .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
        when (call.method) {
          "getFreeDiskSpace" -> handleGetFreeDiskSpace(result)
          else -> result.notImplemented()
        }
      }
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LICENSE_CHANNEL_NAME)
      .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
        when (call.method) {
          "uninstallApp" -> handleUninstallApp(result)
          else -> result.notImplemented()
        }
      }
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATE_CHANNEL_NAME)
      .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
        when (call.method) {
          "installApk" -> handleInstallApk(call, result)
          else -> result.notImplemented()
        }
      }
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, EXPORT_NOTIFICATION_CHANNEL_NAME)
      .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
        when (call.method) {
          "requestPermission" -> handleRequestNotificationPermission(result)
          "start" -> {
            ExportForegroundService.start(this, call.argument<String>("name") ?: "音频导出")
            result.success(null)
          }
          "update" -> {
            ExportForegroundService.update(
              this,
              call.argument<String>("name") ?: "音频导出",
              call.argument<Int>("progress") ?: 0,
            )
            result.success(null)
          }
          "complete" -> {
            ExportForegroundService.complete(
              this,
              call.argument<String>("title") ?: "音频导出",
              call.argument<String>("body") ?: "",
              call.argument<Boolean>("failed") == true,
            )
            result.success(null)
          }
          else -> result.notImplemented()
        }
      }
  }

  private fun handleRequestNotificationPermission(result: MethodChannel.Result) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
      ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) ==
      PackageManager.PERMISSION_GRANTED
    ) {
      result.success(true)
      return
    }
    pendingNotificationResult = result
    ActivityCompat.requestPermissions(
      this,
      arrayOf(Manifest.permission.POST_NOTIFICATIONS),
      REQUEST_POST_NOTIFICATIONS,
    )
  }

  override fun onRequestPermissionsResult(
    requestCode: Int,
    permissions: Array<out String>,
    grantResults: IntArray,
  ) {
    super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    if (requestCode == REQUEST_POST_NOTIFICATIONS) {
      val result = pendingNotificationResult ?: return
      pendingNotificationResult = null
      result.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
    }
  }

  /**
   * 应用内更新：通过 FileProvider 把 cache 目录中的新 APK 交给系统安装器。
   * Android 8+ 若未授予「安装未知应用」权限，先跳转系统设置页，返回 false 让 Dart 侧提示用户重试。
   * 覆盖安装需与旧包使用同一 keystore，否则系统会拒绝覆盖。
   */
  private fun handleInstallApk(call: MethodCall, result: MethodChannel.Result) {
    val path = call.argument<String>("path")
    val apk = if (path.isNullOrEmpty()) null else File(path)
    if (apk == null || !apk.exists() || !apk.isFile) {
      result.error("APK_MISSING", "安装包不存在，请重新下载", null)
      return
    }
    runOnUiThread {
      try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
          val settings = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:$packageName"),
          )
          startActivity(settings)
          result.success(false)
          return@runOnUiThread
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", apk)
        val installIntent = Intent(Intent.ACTION_VIEW).apply {
          setDataAndType(uri, "application/vnd.android.package-archive")
          addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(installIntent)
        result.success(true)
      } catch (e: Exception) {
        result.error("INSTALL_FAILED", e.message ?: "无法打开系统安装页面", null)
      }
    }
  }

  /// 打开系统卸载流程：优先 package installer 卸载确认页（ACTION_UNINSTALL_PACKAGE），
  /// 其次 ACTION_DELETE，均不可用时兜底跳到系统「应用详情」页让用户手动卸载
  private fun handleUninstallApp(result: MethodChannel.Result) {
    runOnUiThread {
      val packageUri = Uri.parse("package:$packageName")
      val actionUninstall = "android.intent.action.UNINSTALL_PACKAGE"
      val intents = listOf(
        Intent(actionUninstall).apply {
          data = packageUri
          putExtra(Intent.EXTRA_RETURN_RESULT, false)
        },
        Intent(Intent.ACTION_DELETE).apply {
          data = packageUri
        },
        Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
          data = packageUri
        },
      )
      for (intent in intents) {
        try {
          startActivity(intent)
          result.success(true)
          return@runOnUiThread
        } catch (_: Exception) {
          // 当前系统不支持该卸载入口时继续尝试下一个
        }
      }
      result.error(
        "UNINSTALL_FAILED",
        "无法打开系统卸载页面，请到系统设置中卸载本应用",
        null,
      )
    }
  }

  /// 导出前后台自动存入公开音乐库 Music/AudioClipper（API 29+ 零权限；API < 29 需存储权限，失败由 Dart 侧兜底提示）
  private fun handleSaveToMusicLibrary(call: MethodCall, result: MethodChannel.Result) {
    val sourcePath = call.argument<String>("sourcePath")
    val suggestedName = call.argument<String>("suggestedName") ?: "export"
    val mimeType = call.argument<String>("mimeType") ?: "audio/mpeg"
    val sourceFile = if (sourcePath != null) File(sourcePath) else null
    if (sourceFile == null || !sourceFile.exists()) {
      result.error("SOURCE_MISSING", "Export file not found", null)
      return
    }
    try {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        val resolver = contentResolver
        val values = ContentValues().apply {
          put(MediaStore.Audio.Media.DISPLAY_NAME, suggestedName)
          put(MediaStore.Audio.Media.MIME_TYPE, mimeType)
          put(
            MediaStore.Audio.Media.RELATIVE_PATH,
            "${Environment.DIRECTORY_MUSIC}/$MUSIC_FOLDER",
          )
          put(MediaStore.Audio.Media.IS_PENDING, 1)
        }
        val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri = resolver.insert(collection, values)
        if (uri == null) {
          result.error("MEDIA_STORE_FAILED", "Cannot create media entry", null)
          return
        }
        try {
          val out = resolver.openOutputStream(uri)
          if (out == null) {
            resolver.delete(uri, null, null)
            result.error("MEDIA_STORE_FAILED", "Cannot open output stream", null)
            return
          }
          out.use { target ->
            FileInputStream(sourceFile).use { input ->
              input.copyTo(target)
            }
          }
          values.clear()
          values.put(MediaStore.Audio.Media.IS_PENDING, 0)
          resolver.update(uri, values, null, null)
        } catch (e: Exception) {
          resolver.delete(uri, null, null)
          throw e
        }
        result.success(
          mapOf(
            "uri" to uri.toString(),
            "name" to "${Environment.DIRECTORY_MUSIC}/$MUSIC_FOLDER/$suggestedName",
          ),
        )
      } else {
        val dir = File(
          Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC),
          MUSIC_FOLDER,
        )
        if (!dir.exists() && !dir.mkdirs()) {
          throw IllegalStateException("无法创建音乐目录")
        }
        val target = File(dir, suggestedName)
        FileInputStream(sourceFile).use { input ->
          target.outputStream().use { out -> input.copyTo(out) }
        }
        result.success(
          mapOf(
            "uri" to Uri.fromFile(target).toString(),
            "name" to "${Environment.DIRECTORY_MUSIC}/$MUSIC_FOLDER/$suggestedName",
          ),
        )
      }
    } catch (e: Exception) {
      result.error("MEDIA_STORE_FAILED", e.message ?: "Save to music library failed", null)
    }
  }

  /// 打开系统文件管理器中的音乐导出目录。
  /// 兼容策略（国内 ROM 文件管理器普遍不支持直接 ACTION_VIEW 目录 URI）：
  /// 1) DocumentsUI 目录 ACTION_VIEW；2) 系统目录选择器定位到该目录；
  /// 3) 系统文件管理器首页；4) 播放/打开导出的文件本身；全部失败才返回 false。
  private fun handleOpenDirectory(call: MethodCall, result: MethodChannel.Result) {
    val directory = call.argument<String>("directory") ?: "Music/$MUSIC_FOLDER"
    val fileUri = call.argument<String>("fileUri")
    val docUri = DocumentsContract.buildDocumentUri(
      "com.android.externalstorage.documents",
      "primary:$directory",
    )
    val dirView = Intent(Intent.ACTION_VIEW).apply {
      setDataAndType(docUri, DocumentsContract.Document.MIME_TYPE_DIR)
      addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    if (tryStartActivity(dirView)) {
      result.success(true)
      return
    }
    val treeIntent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
      // EXTRA_INITIAL_URI：系统文件选择器直接定位到 Music/AudioClipper
      putExtra("android.provider.extra.INITIAL_URI", docUri)
      addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    if (tryStartActivity(treeIntent)) {
      result.success(true)
      return
    }
    val filesHome = Intent(Intent.ACTION_MAIN).apply {
      addCategory(Intent.CATEGORY_APP_FILES)
      addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    if (tryStartActivity(filesHome)) {
      result.success(true)
      return
    }
    if (!fileUri.isNullOrEmpty()) {
      val openFile = Intent(Intent.ACTION_VIEW).apply {
        setDataAndType(Uri.parse(fileUri), "audio/*")
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
      }
      if (tryStartActivity(openFile)) {
        result.success(true)
        return
      }
    }
    result.success(false)
  }

  private fun tryStartActivity(intent: Intent): Boolean {
    return try {
      startActivity(intent)
      true
    } catch (_: Exception) {
      false
    }
  }

  /// 删除 MediaStore 音乐库条目（导出作品删除时调用）
  private fun handleDeleteFromLibrary(call: MethodCall, result: MethodChannel.Result) {
    val uriString = call.argument<String>("uri")
    if (uriString.isNullOrEmpty()) {
      result.success(false)
      return
    }
    try {
      val deleted = contentResolver.delete(Uri.parse(uriString), null, null)
      result.success(deleted > 0)
    } catch (e: Exception) {
      result.error("DELETE_FAILED", e.message, null)
    }
  }

  /// 清空本 App 在 Music/AudioClipper 下的全部导出条目（拉黑 / 删除授权清空本地数据时调用）
  private fun handleClearAllLibraryExports(result: MethodChannel.Result) {
    try {
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val selection = "${MediaStore.Audio.Media.RELATIVE_PATH} LIKE ?"
        val args = arrayOf("${Environment.DIRECTORY_MUSIC}/$MUSIC_FOLDER%")
        val ids = mutableListOf<Long>()
        contentResolver.query(
          collection,
          arrayOf(MediaStore.Audio.Media._ID),
          selection,
          args,
          null,
        )?.use { cursor ->
          val idIndex = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
          while (cursor.moveToNext()) {
            ids.add(cursor.getLong(idIndex))
          }
        }
        var deleted = 0
        for (id in ids) {
          try {
            val uri = ContentUris.withAppendedId(collection, id)
            if (contentResolver.delete(uri, null, null) > 0) deleted++
          } catch (_: Exception) {
            // 单个条目无权限或已删除时跳过
          }
        }
        result.success(deleted)
      } else {
        val dir = File(
          Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_MUSIC),
          MUSIC_FOLDER,
        )
        var deleted = 0
        if (dir.exists()) {
          dir.listFiles()?.forEach { file ->
            try {
              if (file.delete()) deleted++
            } catch (_: Exception) {
              // 忽略单个文件删除失败
            }
          }
        }
        result.success(deleted)
      }
    } catch (e: Exception) {
      result.error("CLEAR_FAILED", e.message ?: "Clear exports failed", null)
    }
  }

  private fun handleGetFreeDiskSpace(result: MethodChannel.Result) {
    try {
      val stat = StatFs(filesDir.absolutePath)
      result.success(stat.availableBytes)
    } catch (e: Exception) {
      result.error("STAT_FAILED", e.message, null)
    }
  }

  private fun handlePickAndSave(call: MethodCall, result: MethodChannel.Result) {
    if (pendingResult != null) {
      result.error("BUSY", "Another save dialog is already open", null)
      return
    }
    val sourcePath = call.argument<String>("sourcePath")
    val suggestedName = call.argument<String>("suggestedName") ?: "export"
    val mimeType = call.argument<String>("mimeType") ?: "audio/mpeg"
    if (sourcePath == null || !File(sourcePath).exists()) {
      result.error("SOURCE_MISSING", "Export file not found", null)
      return
    }

    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
      type = mimeType
      addCategory(Intent.CATEGORY_OPENABLE)
      putExtra(Intent.EXTRA_TITLE, suggestedName)
    }
    pendingResult = result
    pendingSourcePath = sourcePath
    try {
      @Suppress("DEPRECATION")
      startActivityForResult(intent, REQUEST_CREATE_DOCUMENT)
    } catch (e: Exception) {
      pendingResult = null
      pendingSourcePath = null
      result.error("PICK_FAILED", e.message, null)
    }
  }

  @Suppress("DEPRECATION")
  @Deprecated("Deprecated in Java")
  override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
    if (requestCode == REQUEST_CREATE_DOCUMENT) {
      val result = pendingResult ?: return
      val sourcePath = pendingSourcePath
      pendingResult = null
      pendingSourcePath = null

      if (resultCode != Activity.RESULT_OK || data?.data == null) {
        result.success(null)
        return
      }
      val uri: Uri = data.data!!
      if (copyToUri(sourcePath, uri)) {
        val displayName = queryDisplayName(uri) ?: uri.lastPathSegment ?: "export"
        result.success(mapOf("uri" to uri.toString(), "name" to displayName))
      } else {
        result.error("WRITE_FAILED", "Failed to write to selected location", null)
      }
      return
    }
    super.onActivityResult(requestCode, resultCode, data)
  }

  private fun copyToUri(sourcePath: String?, uri: Uri): Boolean {
    if (sourcePath == null) return false
    return try {
      val out = contentResolver.openOutputStream(uri) ?: return false
      out.use { target ->
        FileInputStream(File(sourcePath)).use { input ->
          input.copyTo(target)
        }
      }
      true
    } catch (_: Exception) {
      false
    }
  }

  private fun queryDisplayName(uri: Uri): String? {
    return try {
      val cursor = contentResolver.query(
        uri,
        arrayOf(OpenableColumns.DISPLAY_NAME),
        null,
        null,
        null,
      ) ?: return null
      cursor.use {
        if (it.moveToFirst()) {
          it.getString(it.getColumnIndexOrThrow(OpenableColumns.DISPLAY_NAME))
        } else {
          null
        }
      }
    } catch (_: Exception) {
      null
    }
  }
}
