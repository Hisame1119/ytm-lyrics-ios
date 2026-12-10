import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/cache/lyrics_cache_store.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/providers/lyrics_repository.dart';
import 'package:ytm_lyrics_ios/features/lyrics/domain/lyrics_models.dart';
import 'package:ytm_lyrics_ios/features/lyrics/domain/lyrics_provider.dart';

class _CountingFakeProvider implements LyricsProvider {
  int fetchCount = 0;

  @override
  LyricsProviderType get type => LyricsProviderType.unison;

  @override
  String get displayName => 'Unison';

  @override
  Future<LyricsDocument?> fetchLyrics(
    LyricsQuery query, {
    CancelToken? cancelToken,
  }) async {
    fetchCount++;
    return LyricsDocument(
      videoId: query.videoId,
      title: query.title,
      artist: query.artist,
      album: 'TestAlbum',
      syncLevel: LyricsSyncLevel.syllable,
      source: LyricsProviderType.unison,
      confidence: 'high',
      defaultOffsetMs: -40,
      agents: const ['v1', 'v2'],
      attribution: const LyricsAttribution(
        providerName: 'Unison',
        providerUrl: 'https://unison.betterlyrics.org/',
        songPageUrl: 'https://unison.betterlyrics.org/song/abc',
        submitterDisplayName: 'CuratorA',
        submitterKeyId: 'curator_01',
        unisonLyricsId: 13529,
      ),
      lines: const [
        LyricsLine(
          index: 0,
          startMs: 1000,
          endMs: 4200,
          agentId: 'v1',
          spans: [
            LyricsSpan(
              text: 'Starlight',
              startMs: 1000,
              endMs: 2500,
              hasTrailingSpace: true,
            ),
            LyricsSpan(text: 'signal', startMs: 2500, endMs: 4200),
          ],
          text: 'Starlight signal',
          translation: '星明かりの合図',
          transliteration: 'sutaaraito shigunaru',
          backgroundVocals: [
            LyricsSpan(
              text: 'oh',
              startMs: 3600,
              endMs: 4100,
              isBackgroundVocal: true,
            ),
          ],
          transliterationSpans: [
            LyricsSpan(text: 'su', startMs: 1000, endMs: 1600),
          ],
        ),
      ],
    );
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('LyricsDocument JSON serialization preserves Unison attribution, sourceLanguage, translationsByLang, and spans', () {
    const doc = LyricsDocument(
      videoId: 'vid_1',
      title: 'Test Title',
      artist: 'Test Artist',
      album: 'Test Album',
      syncLevel: LyricsSyncLevel.syllable,
      source: LyricsProviderType.unison,
      sourceLanguage: 'en',
      confidence: '0.96',
      defaultOffsetMs: 120,
      agents: ['v1', 'v2'],
      attribution: LyricsAttribution(
        providerName: 'Unison',
        providerUrl: 'https://unison.betterlyrics.org/',
        songPageUrl: 'https://unison.betterlyrics.org/song/vid_1',
        submitterDisplayName: 'CuratorOne',
        submitterKeyId: 'key_99',
      ),
      lines: [
        LyricsLine(
          index: 0,
          startMs: 500,
          endMs: 3000,
          agentId: 'v2',
          spans: [
            LyricsSpan(
              text: 'Echo',
              startMs: 500,
              endMs: 1500,
              hasTrailingSpace: true,
            ),
          ],
          text: 'Echo',
          backgroundVocals: [
            LyricsSpan(
              text: 'ah',
              startMs: 2000,
              endMs: 2900,
              isBackgroundVocal: true,
            ),
          ],
          translation: 'こだま',
          translationsByLang: {'ja': 'こだま', 'ko': '메아리'},
          transliteration: 'ekou',
          transliterationSpans: [
            LyricsSpan(text: 'e', startMs: 500, endMs: 900),
          ],
        ),
      ],
    );

    final decoded = LyricsDocument.fromJson(doc.toJson());
    expect(decoded.videoId, 'vid_1');
    expect(decoded.syncLevel, LyricsSyncLevel.syllable);
    expect(decoded.source, LyricsProviderType.unison);
    expect(decoded.sourceLanguage, 'en');
    expect(decoded.confidence, '0.96');
    expect(decoded.defaultOffsetMs, 120);
    expect(decoded.agents, ['v1', 'v2']);
    expect(decoded.attribution?.providerName, 'Unison');
    expect(decoded.attribution?.submitterDisplayName, 'CuratorOne');
    expect(
      decoded.attribution?.submitterProfileUrl,
      'https://unison.betterlyrics.org/curator/key_99',
    );
    expect(decoded.lines.first.translationsByLang, {'ja': 'こだま', 'ko': '메아리'});
    expect(
      decoded.lines.first.backgroundVocals.single.isBackgroundVocal,
      isTrue,
    );
    expect(decoded.lines.first.transliterationSpans.single.text, 'e');
  });

  test('LyricsCacheStore enforces LRU limit and TTL expiry', () async {
    final store = LyricsCacheStore(maxEntries: 2);
    final baseTime = DateTime.utc(2026, 6, 1, 12);

    LyricsFetchOutcome makeOutcome(String id) => LyricsFetchOutcome(
      document: LyricsDocument(
        videoId: id,
        title: 'Track $id',
        artist: 'Artist',
        syncLevel: LyricsSyncLevel.line,
        lines: const [],
        source: LyricsProviderType.lrclib,
      ),
      attemptedProviders: const ['Unison', 'LRCLIB'],
    );

    await store.save(
      'k1',
      makeOutcome('v1'),
      baseTime.add(const Duration(hours: 1)),
    );
    await store.save(
      'k2',
      makeOutcome('v2'),
      baseTime.add(const Duration(hours: 1)),
    );

    // k1 を読み出して MRU に昇格させたあと k3 を保存すると k2 が追い出される
    expect(
      (await store.load('k1', now: baseTime))?.outcome.document.videoId,
      'v1',
    );
    await store.save(
      'k3',
      makeOutcome('v3'),
      baseTime.add(const Duration(hours: 1)),
    );

    expect(await store.count(), 2);
    expect(await store.load('k2', now: baseTime), isNull);
    expect((await store.load('k1', now: baseTime))?.outcome.fromCache, isTrue);
    expect(
      (await store.load('k3', now: baseTime))?.outcome.document.videoId,
      'v3',
    );

    // TTL 期限切れで自動無効化
    expect(
      await store.load('k1', now: baseTime.add(const Duration(hours: 2))),
      isNull,
    );
    await store.clearAll();
    expect(await store.count(), 0);
  });

  test(
    'LyricsRepository hits persistent cache across repository instances',
    () async {
      final store = LyricsCacheStore();
      final provider1 = _CountingFakeProvider();
      final repo1 = LyricsRepository(
        providers: [provider1],
        persistentCache: store,
      );

      const query = LyricsQuery(
        videoId: 'persist_v1',
        title: 'Starlight Signal',
        artist: 'Nova',
      );

      final first = await repo1.getLyrics(query);
      expect(first.fromCache, isFalse);
      expect(provider1.fetchCount, 1);

      final provider2 = _CountingFakeProvider();
      final repo2 = LyricsRepository(
        providers: [provider2],
        persistentCache: store,
      );

      final second = await repo2.getLyrics(query);
      expect(second.fromCache, isTrue);
      expect(provider2.fetchCount, 0);
      expect(second.document.attribution?.submitterDisplayName, 'CuratorA');
      expect(second.document.lines.first.backgroundVocals, isNotEmpty);
    },
  );
}
