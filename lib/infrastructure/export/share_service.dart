/// 系统原生分享服务（F-14，TC-16）
///
/// 使用 share_plus 的 SharePlus.instance.share 以 XFile 拉起系统分享面板，
/// 支持微信 / QQ / AirDrop / 邮件 / 文件 / 云盘等；处理成功、取消与不可用。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// 分享结果
enum ShareOutcome {
  /// 已交给目标应用 / 系统认为分享完成
  success,

  /// 用户关闭了分享面板
  dismissed,

  /// 当前环境不支持分享结果或分享面板不可用
  unavailable,
}

abstract class ShareService {
  Future<ShareOutcome> shareFile({
    required String path,
    String? subject,
  });
}

class SharePlusService implements ShareService {
  @override
  Future<ShareOutcome> shareFile({
    required String path,
    String? subject,
  }) async {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path)],
        subject: subject,
        title: subject,
      ),
    );
    switch (result.status) {
      case ShareResultStatus.success:
        return ShareOutcome.success;
      case ShareResultStatus.dismissed:
        return ShareOutcome.dismissed;
      case ShareResultStatus.unavailable:
        return ShareOutcome.unavailable;
    }
  }
}

final shareServiceProvider = Provider<ShareService>(
  (ref) => SharePlusService(),
);
