/// 操作台（波形裁剪内容，对应需求文档 2.2 节、F-03 / F-04 / F-05 / F-06 / F-07）
///
/// 常驻主轨道 + 副轨道：同一音频也可多次裁剪加入主轨道；
/// 右上角保留「添加音频」与「导出」图标。
/// 离开页面时停止所有试听，保证后台无残留音频。
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/hand_drawn.dart';
import '../../app/router.dart';
import '../../core/utils/app_toast.dart';
import '../../core/utils/audio_playback_coordinator.dart';
import '../../core/utils/undo_focus.dart';
import '../../domain/models/audio_source.dart';
import '../../infrastructure/storage/demo_audio_service.dart';
import '../../infrastructure/storage/onboarding_storage.dart';
import '../editor/editor_provider.dart';
import '../editor/widgets/add_audio_sheet.dart';
import '../editor/widgets/main_track.dart';
import '../editor/widgets/sub_track_carousel.dart';
import '../library/audio_library_provider.dart';
import '../library/widgets/import_progress_dialog.dart';
import 'widgets/first_run_guide.dart';
import '../splice/splice_provider.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  late final PlaybackCoordinator _coordinator;
  bool _showGuide = false;
  bool _demoLoading = false;

  @override
  void initState() {
    super.initState();
    unawaited(_checkDemoGuide());
  }

  Future<void> _checkDemoGuide() async {
    final shouldShow = await ref
        .read(onboardingStorageProvider)
        .shouldShowDemoGuide();
    if (mounted && shouldShow) {
      setState(() => _showGuide = true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _coordinator = ref.read(audioPlaybackCoordinatorProvider);
  }

  @override
  void dispose() {
    // 离开操作台（页面销毁、切后台销毁）时立即停止所有试听
    unawaited(_coordinator.stopAll());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editor = ref.watch(editorProvider);
    final spliceCanUndo = ref.watch(spliceProvider.select((s) => s.canUndo));
    final spliceCanRedo = ref.watch(spliceProvider.select((s) => s.canRedo));
    final canUndo = editor.canUndo || spliceCanUndo;
    final canRedo = editor.canRedo || spliceCanRedo;
    final libraryRestored = ref.watch(
      audioLibraryProvider.select((s) => s.restored),
    );

    ref.listen<String?>(
      editorProvider.select((s) => s.errorMessage),
      (_, error) => _showError(context, error),
    );
    ref.listen<String?>(
      spliceProvider.select((s) => s.errorMessage),
      (_, error) => _showError(context, error),
    );

    final ink = HandDrawn.inkOf(Theme.of(context).brightness);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): () =>
            unawaited(_undo(ref)),
        const SingleActivator(
          LogicalKeyboardKey.keyZ,
          control: true,
          shift: true,
        ): () => unawaited(_redo(ref)),
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): () =>
            unawaited(_redo(ref)),
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('波形裁剪'),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(2),
            child: Container(height: 2, color: ink),
          ),
          actions: [
            IconButton(
              key: const ValueKey('replay_onboarding_button'),
              onPressed: _replayGuide,
              icon: const Icon(Icons.help_outline),
              tooltip: '重看引导',
            ),
            IconButton(
              key: const ValueKey('undo_button'),
              onPressed: canUndo ? () => unawaited(_undo(ref)) : null,
              icon: const Icon(Icons.undo),
              tooltip: '撤销',
            ),
            IconButton(
              key: const ValueKey('redo_button'),
              onPressed: canRedo ? () => unawaited(_redo(ref)) : null,
              icon: const Icon(Icons.redo),
              tooltip: '重做',
            ),
            IconButton(
              onPressed: () => _openAddAudioSheet(context, ref),
              icon: const Icon(Icons.add_circle_outline),
              tooltip: '添加音频',
            ),
            IconButton(
              onPressed: () => _goExport(context, ref),
              icon: const Icon(Icons.ios_share),
              tooltip: '导出',
            ),
          ],
        ),
        body: PaperBackground(
          child: editor.sources.isEmpty
              ? (!libraryRestored
                    ? const Center(child: CircularProgressIndicator())
                    : _showGuide
                        ? SafeArea(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(16),
                              child: FirstRunGuideCard(
                                loading: _demoLoading,
                                onStart: _startDemo,
                                onSkip: _skipDemo,
                              ),
                            ),
                          )
                        : const Center(child: Text('暂无音频')))
              : SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const MainTrack(),
                        SubTrackCarousel(
                          subTracks: editor.selectedSourceIds
                              .map(editor.sourceOf)
                              .whereType<AudioSource>()
                              .toList(),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  /// 撤销：优先撤销最近操作所属状态域，用尽后再回退到另一状态域
  static Future<void> _undo(WidgetRef ref) async {
    final focus = ref.read(undoFocusProvider);
    final editor = ref.read(editorProvider);
    final splice = ref.read(spliceProvider);
    if (focus == UndoOwner.splice && splice.canUndo) {
      await ref.read(spliceProvider.notifier).undo();
    } else if (editor.canUndo) {
      await ref.read(editorProvider.notifier).undo();
    } else if (splice.canUndo) {
      await ref.read(spliceProvider.notifier).undo();
    }
  }

  /// 重做：与撤销对应的反向派发
  static Future<void> _redo(WidgetRef ref) async {
    final focus = ref.read(undoFocusProvider);
    final editor = ref.read(editorProvider);
    final splice = ref.read(spliceProvider);
    if (focus == UndoOwner.splice && splice.canRedo) {
      await ref.read(spliceProvider.notifier).redo();
    } else if (editor.canRedo) {
      await ref.read(editorProvider.notifier).redo();
    } else if (splice.canRedo) {
      await ref.read(spliceProvider.notifier).redo();
    }
  }

  Future<void> _startDemo() async {
    if (_demoLoading) return;
    setState(() => _demoLoading = true);
    try {
      final path = await ref.read(demoAudioServiceProvider).ensureDemoFile();
      final source = await ref.read(fileImportServiceProvider).cachePickedFile(
            path,
            originalName: DemoAudioService.demoName,
            ext: 'wav',
          );
      await ref.read(audioLibraryProvider.notifier).importCachedSource(source);
      ref.read(editorProvider.notifier).addImportedSource(source);
      await ref.read(onboardingStorageProvider).markDemoGuideSeen();
      if (!mounted) return;
      setState(() {
        _showGuide = false;
        _demoLoading = false;
      });
      AppToast.show(context, '示例已导入，拖动波形试试裁剪吧');
    } catch (e) {
      if (!mounted) return;
      setState(() => _demoLoading = false);
      AppToast.show(context, '示例导入失败，请直接添加音频：$e');
    }
  }

  Future<void> _skipDemo() async {
    await ref.read(onboardingStorageProvider).markDemoGuideSeen();
    if (mounted) setState(() => _showGuide = false);
  }

  Future<void> _replayGuide() async {
    await ref.read(onboardingStorageProvider).resetDemoGuide();
    if (mounted) setState(() => _showGuide = true);
  }

  Future<void> _goExport(BuildContext context, WidgetRef ref) async {
    await ref.read(audioPlaybackCoordinatorProvider).stopAll();
    if (context.mounted) {
      Navigator.pushNamed(context, AppRoutes.export);
    }
  }

  /// 右上角「添加音频」：选择已导入音频加入副轨道，或导入新音频
  Future<void> _openAddAudioSheet(BuildContext context, WidgetRef ref) async {
    final result = await showAddAudioSheet(context);
    if (result == null || !context.mounted) return;
    if (result.action == AddAudioAction.importNew) {
      await _importAudio(context, ref);
      return;
    }
    final verb = result.added == true ? '已加入副轨道' : '已移出副轨道';
    AppToast.show(context, '$verb：${result.sourceName ?? ''}');
  }

  /// 在裁剪页导入新音频并自动加入副轨道（导入过程弹出进度对话框）
  Future<void> _importAudio(BuildContext context, WidgetRef ref) async {
    final imported = await importAudioWithProgressDialog(context, ref);
    if (imported != null) {
      ref.read(editorProvider.notifier).addImportedSource(imported);
      if (context.mounted) {
        AppToast.show(context, '已导入：${imported.originalName}');
      }
    } else {
      final error = ref.read(audioLibraryProvider).errorMessage;
      if (context.mounted) _showError(context, error);
    }
  }

  static void _showError(BuildContext context, String? error) {
    if (error != null && context.mounted) {
      AppToast.show(context, error);
    }
  }
}
