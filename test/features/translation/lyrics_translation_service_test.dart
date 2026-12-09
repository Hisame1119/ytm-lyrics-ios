import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ytm_lyrics_ios/features/lyrics/domain/lyrics_models.dart';
import 'package:ytm_lyrics_ios/features/translation/data/kana_romaji_converter.dart';
import 'package:ytm_lyrics_ios/features/translation/data/lyrics_translation_service.dart';
import 'package:ytm_lyrics_ios/features/translation/domain/translation_models.dart';

class _FakeTranslateAdapter implements HttpClientAdapter {
  _FakeTranslateAdapter(this._responder);

  final dynamic Function(RequestOptions options) _responder;
  int requestCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestCount++;
    final payload = _responder(options);
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _ThrowingAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test(
    'KanaRomajiConverter converts hiragana and katakana to Hepburn romaji',
    () {
      expect(KanaRomajiConverter.toRomaji('ひかり しゃしん'), 'hikari shashin');
      expect(KanaRomajiConverter.toRomaji('まって コーヒー'), 'matte koohii');
      expect(KanaRomajiConverter.toRomaji('しんあい'), "shin'ai");
    },
  );

  test('LyricsTranslationService translates missing lines without overwriting TTML data and hits cache', () async {
    final adapter = _FakeTranslateAdapter((_) {
      return [
        [
          ['Missing line translated', '原曲2', null, 'hara kyoku 2'],
        ],
        null,
        'ja',
      ];
    });
    final dio = Dio()..httpClientAdapter = adapter;
    final service = LyricsTranslationService(dio: dio);

    const doc = LyricsDocument(
      videoId: 'tr_vid_1',
      title: 'Test',
      artist: 'Artist',
      syncLevel: LyricsSyncLevel.syllable,
      source: LyricsProviderType.unison,
      lines: [
        LyricsLine(
          index: 0,
          startMs: 0,
          endMs: 2000,
          spans: [],
          text: '既存の歌詞行',
          translation: 'Existing TTML translation',
          transliteration: 'existing romaji',
        ),
        LyricsLine(
          index: 1,
          startMs: 2000,
          endMs: 4000,
          spans: [],
          text: '欠落した歌詞行',
        ),
      ],
    );

    final first = await service.enhanceDocument(
      doc,
      targetLanguage: TranslationTargetLanguage.en,
    );
    expect(adapter.requestCount, 1);
    expect(first.lines[0].translation, 'Existing TTML translation');
    expect(first.lines[0].transliteration, 'existing romaji');
    expect(first.lines[1].translation, 'Missing line translated');
    expect(first.lines[1].transliteration, 'hara kyoku 2');

    // 2回目はキャッシュヒットにより HTTP リクエストを増やさない
    final second = await service.enhanceDocument(
      doc,
      targetLanguage: TranslationTargetLanguage.en,
    );
    expect(adapter.requestCount, 1);
    expect(second.lines[1].translation, 'Missing line translated');
  });

  test(
    'skips translation when detected source matches target language',
    () async {
      final adapter = _FakeTranslateAdapter((_) {
        return [
          [
            ['同じ日本語テキスト', '同じ日本語テキスト', null, 'onaji nihongo tekisuto'],
          ],
          null,
          'ja',
        ];
      });
      final dio = Dio()..httpClientAdapter = adapter;
      final service = LyricsTranslationService(dio: dio);

      const doc = LyricsDocument(
        videoId: 'tr_same_lang',
        title: 'SameLang',
        artist: 'Artist',
        syncLevel: LyricsSyncLevel.line,
        source: LyricsProviderType.lrclib,
        lines: [
          LyricsLine(
            index: 0,
            startMs: 0,
            endMs: 2000,
            spans: [],
            text: '同じ日本語テキスト',
          ),
        ],
      );

      final enhanced = await service.enhanceDocument(
        doc,
        targetLanguage: TranslationTargetLanguage.ja,
      );
      expect(enhanced.lines.first.translation, isNull);
      expect(enhanced.lines.first.transliteration, 'onaji nihongo tekisuto');
    },
  );

  test(
    'falls back to local KanaRomajiConverter when network is unavailable',
    () async {
      final dio = Dio()..httpClientAdapter = _ThrowingAdapter();
      final service = LyricsTranslationService(dio: dio);

      const doc = LyricsDocument(
        videoId: 'tr_offline',
        title: 'Offline',
        artist: 'Artist',
        syncLevel: LyricsSyncLevel.line,
        source: LyricsProviderType.lrclib,
        lines: [
          LyricsLine(
            index: 0,
            startMs: 0,
            endMs: 2000,
            spans: [],
            text: 'ひかり しゃしん',
          ),
        ],
      );

      final enhanced = await service.enhanceDocument(
        doc,
        targetLanguage: TranslationTargetLanguage.en,
      );
      expect(enhanced.lines.first.translation, isNull);
      expect(enhanced.lines.first.transliteration, 'hikari shashin');
    },
  );

  test('when generateTranslation is false, never applies or caches machine translation while preserving embedded translation and supporting romaji', () async {
    SharedPreferences.setMockInitialValues({
      'lyrics_translation_v1::tr_no_auto::ja': jsonEncode({
        'translations': {'Foreign line': '古い機械翻訳'},
        'transliterations': <String, String>{},
      }),
    });

    final adapter = _FakeTranslateAdapter((_) {
      return [
        [
          ['勝手な自動翻訳', 'ひかり', null, 'hikari'],
        ],
        null,
        'ja',
      ];
    });
    final service = LyricsTranslationService(
      dio: Dio()..httpClientAdapter = adapter,
    );

    const doc = LyricsDocument(
      videoId: 'tr_no_auto',
      title: 'NoAuto',
      artist: 'Artist',
      syncLevel: LyricsSyncLevel.line,
      source: LyricsProviderType.unison,
      lines: [
        LyricsLine(
          index: 0,
          startMs: 0,
          endMs: 2000,
          spans: [],
          text: 'Foreign line',
        ),
        LyricsLine(
          index: 1,
          startMs: 2000,
          endMs: 4000,
          spans: [],
          text: 'ひかり',
          translation: 'Embedded light',
        ),
      ],
    );

    final result = await service.enhanceDocument(
      doc,
      targetLanguage: TranslationTargetLanguage.ja,
      generateTranslation: false,
      generateTransliteration: true,
    );

    // Only the non-Latin line triggers romaji lookup; Foreign line is neither requested nor filled from cache.
    expect(adapter.requestCount, 1);
    expect(result.lines[0].translation, isNull);
    expect(result.lines[1].translation, 'Embedded light');
    expect(result.lines[1].transliteration, 'hikari');

    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(
      prefs.getString('lyrics_translation_v1::tr_no_auto::ja')!,
    ) as Map<String, dynamic>;
    expect(saved['translations'], isEmpty);
  });
}
