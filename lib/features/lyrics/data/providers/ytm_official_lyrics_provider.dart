import 'package:dio/dio.dart';

import '../../domain/lyrics_models.dart';
import '../../domain/lyrics_provider.dart';

/// Priority 3: YouTube Music 公式歌詞プロバイダ（Phase 2 で InnerTube 連携を接続）。
class YtmOfficialLyricsProvider implements LyricsProvider {
  const YtmOfficialLyricsProvider();

  @override
  LyricsProviderType get type => LyricsProviderType.ytmOfficial;

  @override
  String get displayName => 'YouTube Music';

  @override
  Future<LyricsDocument?> fetchLyrics(
    LyricsQuery query, {
    CancelToken? cancelToken,
  }) async {
    return null;
  }
}
