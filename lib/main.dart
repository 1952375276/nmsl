/// 应用入口：AudioSession 初始化、Riverpod 容器、主题、路由与全局错误兜底
/// 对应需求文档 2.2 / 4.2 节、F-05（iOS 静音键仍可出声）、F-15（异常兜底）
library;

import 'dart:async';
import 'dart:ui';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/hand_drawn.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'core/utils/audio_interruption_watcher.dart';
import 'core/utils/audio_playback_coordinator.dart';
import 'core/utils/file_cache_manager.dart';
import 'features/license/license_gate.dart';
import 'features/version/version_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // F-15 全局错误兜底：记录未捕获异常；release 下用中文友好错误页替代红屏/白屏
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('未捕获异常：$error\n$stack');
    return true;
  };
  if (!kDebugMode) {
    ErrorWidget.builder = (details) => const _FriendlyErrorWidget();
  }

  // 首帧前只做必要初始化；耗时的音频会话配置与缓存清理放到 runApp 后并行执行，
  // 避免白屏时间被串行 await 拉长
  runApp(const ProviderScope(child: AudioClipperApp()));

  // iOS 静音键兼容：配置 playback 类别，拨下静音键仍可试听（文档 2.7 避坑规范 3）
  unawaited(_configureAudioSession());
  // 清理超过 24 小时的临时工作缓存与上次异常退出的导出临时残留（文档 2.7 避坑规范 5）
  unawaited(_cleanStartupCache());
}

Future<void> _configureAudioSession() async {
  try {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
  } catch (_) {
    // 配置失败不影响启动
  }
}

Future<void> _cleanStartupCache() async {
  try {
    await FileCacheManager.cleanExpiredCache();
    await FileCacheManager.cleanExportTempFiles();
  } catch (_) {
    // 清理失败不影响启动
  }
}

class _FriendlyErrorWidget extends StatelessWidget {
  const _FriendlyErrorWidget();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: HandDrawn.lightPaper,
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            '页面出现异常，请返回重试',
            textDirection: TextDirection.ltr,
            style: TextStyle(
              fontFamily: HandDrawn.fontFamily,
              color: HandDrawn.lightInk,
              fontSize: 15,
            ),
          ),
        ),
      ),
    );
  }
}

class AudioClipperApp extends ConsumerStatefulWidget {
  const AudioClipperApp({super.key});

  @override
  ConsumerState<AudioClipperApp> createState() => _AudioClipperAppState();
}

class _AudioClipperAppState extends ConsumerState<AudioClipperApp>
    with WidgetsBindingObserver {
  AudioInterruptionWatcher? _interruptionWatcher;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // F-15 来电 / 拔耳机等音频中断：暂停试听并保留进度
    _interruptionWatcher = AudioInterruptionWatcher(
      ref.read(audioPlaybackCoordinatorProvider),
    );
    unawaited(
      AudioSession.instance
          .then((session) => _interruptionWatcher?.attach(session))
          .catchError((_) {}),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_interruptionWatcher?.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // 切后台 / 锁屏 / 离开应用时停止所有试听，避免后台出声
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      unawaited(ref.read(audioPlaybackCoordinatorProvider).stopAll());
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '音频编辑器',
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      initialRoute: AppRoutes.home,
      routes: AppRoutes.builder,
      // 版本门禁先于授权门禁执行：版本不一致必须更新后才能进入 App
      builder: (context, child) => VersionGate(child: LicenseGate(child: child)),
      debugShowCheckedModeBanner: false,
    );
  }
}
