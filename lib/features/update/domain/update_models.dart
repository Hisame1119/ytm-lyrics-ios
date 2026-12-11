/// 配布サイトの `/version.json` が返す最新版情報。
class LatestVersion {
  const LatestVersion({
    required this.version,
    required this.buildNumber,
    required this.commitTitle,
  });

  /// 表示バージョン（例: `0.1.39`）。
  final String version;

  /// ビルド番号（CI run 番号、単調増加）。
  final int buildNumber;

  /// 更新内容（コミット名）。空文字の場合がある。
  final String commitTitle;

  /// JSON から生成する。必須項目が欠けている・型が違う場合は null。
  static LatestVersion? tryParse(Object? json) {
    if (json is! Map) return null;
    final version = json['version'];
    final buildNumber = json['buildNumber'];
    if (version is! String || version.isEmpty) return null;
    if (buildNumber is! int || buildNumber <= 0) return null;
    final commitTitle = json['commitTitle'];
    return LatestVersion(
      version: version,
      buildNumber: buildNumber,
      commitTitle: commitTitle is String ? commitTitle : '',
    );
  }
}

/// アップデートポップアップを出すべきかどうか。
///
/// 最新ビルドが自ビルドより新しく、かつ閉じたことを記憶したビルドより
/// 新しい場合のみ true。
bool shouldNotifyUpdate({
  required int currentBuildNumber,
  required int latestBuildNumber,
  required int? dismissedBuildNumber,
}) {
  if (latestBuildNumber <= currentBuildNumber) return false;
  if (dismissedBuildNumber != null &&
      latestBuildNumber <= dismissedBuildNumber) {
    return false;
  }
  return true;
}
