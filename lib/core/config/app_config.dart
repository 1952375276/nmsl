/// 应用全局配置（统一修改入口）
///
/// 常用参数集中在这里，改完直接重新编译打包即可；
/// 也支持在命令行用 `--dart-define` 临时覆盖（同名时以命令行为准）。
library;

class AppConfig {
  AppConfig._();

  /// 授权后台基础地址（末尾不要带 /）
  ///
  /// - Android 模拟器访问电脑本机：`http://10.0.2.2:8080`
  /// - 真机（与电脑同一局域网）：`http://电脑局域网IP:8080`，例如 `http://192.168.1.10:8080`
  /// - 正式服务器：`https://你的域名`（建议 HTTPS）
  static const String licenseApiBaseUrl = String.fromEnvironment(
    'LICENSE_API_BASE_URL',
    // defaultValue: 'http://172.20.10.2:8080',
    defaultValue: 'http://124.223.199.242:6666',
  );

  /// 授权接口超时时间（秒）
  static const int licenseApiTimeoutSeconds = 8;

  /// App 在前台时静默复查授权的间隔（分钟）
  static const int licenseRecheckIntervalMinutes = 5;

  static const Duration licenseApiTimeout =
      Duration(seconds: licenseApiTimeoutSeconds);

  static const Duration licenseRecheckInterval =
      Duration(minutes: licenseRecheckIntervalMinutes);
}
