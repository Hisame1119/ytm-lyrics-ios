import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../../app/dio_provider.dart';
import '../../data/update_checker.dart';

/// アップデート確認プロバイダ。
final updateCheckerProvider = Provider<UpdateChecker>((ref) {
  return UpdateChecker(dio: ref.watch(dioProvider));
});

/// 自アプリのバージョン情報。設定画面の表示とアップデート確認で共有する。
final packageInfoProvider = FutureProvider<PackageInfo>((ref) {
  return PackageInfo.fromPlatform();
});
