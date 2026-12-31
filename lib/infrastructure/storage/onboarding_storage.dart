/// 首次上手引导展示标记持久化（仅首次启动显示「3 步试玩」便签，可重看）
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/file_cache_manager.dart';

class OnboardingStorage {
  Future<File> get _file async =>
      File('${(await FileCacheManager.dataDir).path}/onboarding.json');

  Future<bool> shouldShowDemoGuide() async {
    try {
      final file = await _file;
      if (!file.existsSync()) return true;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map && decoded['demoGuideSeen'] == true) return false;
      return true;
    } catch (_) {
      return true;
    }
  }

  Future<void> markDemoGuideSeen() async {
    try {
      final file = await _file;
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode({'demoGuideSeen': true}));
    } catch (_) {
      // 标记失败不影响功能
    }
  }

  /// 供「重看引导」按钮重置
  Future<void> resetDemoGuide() async {
    try {
      final file = await _file;
      if (file.existsSync()) await file.delete();
    } catch (_) {
      // 忽略失败
    }
  }
}

final onboardingStorageProvider = Provider<OnboardingStorage>(
  (ref) => OnboardingStorage(),
);
