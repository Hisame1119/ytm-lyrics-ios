import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/update_models.dart';

/// 最新版情報の取得先。iOS / Android 共通。
const String latestVersionUrl = 'https://kotone.hisameria.com/version.json';

/// ダウンロードボタンで開く配布ページ。
const String downloadPageUrl = 'https://kotone.hisameria.com/';

/// 閉じたビルド番号を記憶する SharedPreferences キー。
const String dismissedBuildKey = 'update_dismissed_build';

/// `/version.json` の取得処理。テストでは差し替える。
typedef LatestVersionFetcher = Future<LatestVersion?> Function();

/// 起動時のアップデート確認。
///
/// 取得失敗・不正な応答はすべて null として扱い、呼び出し側は沈黙する。
class UpdateChecker {
  UpdateChecker({required Dio dio, LatestVersionFetcher? fetcher})
    : _fetcher = fetcher ?? (() => _fetch(dio));

  final LatestVersionFetcher _fetcher;

  static Future<LatestVersion?> _fetch(Dio dio) async {
    final response = await dio.get<Object?>(
      latestVersionUrl,
      options: Options(
        responseType: ResponseType.json,
        connectTimeout: const Duration(seconds: 5),
        sendTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
      ),
    );
    return LatestVersion.tryParse(response.data);
  }

  /// 通知すべき最新版があれば返す。なければ null。
  /// 取得失敗（オフライン・503 等）も null として扱う。
  Future<LatestVersion?> check({required int currentBuildNumber}) async {
    final LatestVersion? latest;
    try {
      latest = await _fetcher();
    } catch (_) {
      return null;
    }
    if (latest == null) return null;
    final prefs = await SharedPreferences.getInstance();
    final dismissed = prefs.getInt(dismissedBuildKey);
    final notify = shouldNotifyUpdate(
      currentBuildNumber: currentBuildNumber,
      latestBuildNumber: latest.buildNumber,
      dismissedBuildNumber: dismissed,
    );
    return notify ? latest : null;
  }

  /// ポップアップを閉じたビルド番号を記憶する（閉じ方は問わない）。
  Future<void> recordDismissed(int buildNumber) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(dismissedBuildKey, buildNumber);
  }
}
