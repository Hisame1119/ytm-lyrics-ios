import 'package:dio/dio.dart';

import 'lyrics_models.dart';

/// 各歌詞ソース（Unison / LRCLIB / YouTube Music 等）の共通インターフェース。
abstract interface class LyricsProvider {
  LyricsProviderType get type;

  String get displayName;

  /// 指定された楽曲クエリから歌詞ドキュメントを取得する。見つからない場合は null。
  Future<LyricsDocument?> fetchLyrics(
    LyricsQuery query, {
    CancelToken? cancelToken,
  });
}
