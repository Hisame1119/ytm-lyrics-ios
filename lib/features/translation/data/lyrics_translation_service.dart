import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../lyrics/domain/lyrics_models.dart';
import '../domain/translation_models.dart';
import 'kana_romaji_converter.dart';

/// オンデマンドバッチ翻訳＋ローマ字変換（端末内キャッシュ付き）サービス。
class LyricsTranslationService {
  LyricsTranslationService({
    required this._dio,
    Future<SharedPreferences>? prefsFuture,
    this.maxCachedDocs = 60,
  }) : _prefsFuture = prefsFuture ?? SharedPreferences.getInstance();

  static const String _cachePrefix = 'lyrics_translation_v1::';
  static const String _indexKey = 'lyrics_translation_index_v1';
  static const String _separator = '\n///\n';
  static final RegExp _splitSeparator = RegExp(
    r'\s*/+\s*/+\s*/+\s*|\s*/\s*/\s*/\s*',
  );

  final Dio _dio;
  final Future<SharedPreferences> _prefsFuture;
  final int maxCachedDocs;

  /// ドキュメント中の既存翻訳／音訳を上書きせず、欠落行のみバッチ補完する。
  Future<LyricsDocument> enhanceDocument(
    LyricsDocument doc, {
    required TranslationTargetLanguage targetLanguage,
    bool generateTranslation = true,
    bool generateTransliteration = true,
    CancelToken? cancelToken,
  }) async {
    if ((!generateTranslation && !generateTransliteration) ||
        doc.lines.isEmpty ||
        doc.syncLevel == LyricsSyncLevel.none ||
        doc.syncLevel == LyricsSyncLevel.instrumental) {
      return doc;
    }

    final cacheId = '${doc.videoId}::${targetLanguage.code}';
    final cached = doc.videoId.trim().isNotEmpty
        ? await _loadCachedDoc(cacheId)
        : null;

    final translatedByText = generateTranslation
        ? Map<String, String>.from(cached?.translations ?? const {})
        : <String, String>{};
    final romajiByText = Map<String, String>.from(
      cached?.transliterations ?? const {},
    );

    final pendingLines = <String>[];
    final seenPending = <String>{};

    for (final line in doc.lines) {
      final raw = line.text.trim();
      if (raw.isEmpty) continue;
      final needTrans =
          generateTranslation &&
          (line.translation == null || line.translation!.trim().isEmpty) &&
          !translatedByText.containsKey(raw);
      final needRomaji =
          generateTransliteration &&
          (line.transliteration == null ||
              line.transliteration!.trim().isEmpty) &&
          ScriptDetector.hasNonLatinScript(raw) &&
          !romajiByText.containsKey(raw);

      if ((needTrans || needRomaji) && seenPending.add(raw)) {
        pendingLines.add(raw);
      }
    }

    if (pendingLines.isNotEmpty) {
      final chunks = _buildChunks(pendingLines);
      for (final chunk in chunks) {
        if (cancelToken?.isCancelled == true) {
          break;
        }
        try {
          final batch = await _requestBatch(
            chunk,
            targetLanguage: targetLanguage,
            cancelToken: cancelToken,
          );
          final sameLang = _isSameLanguage(
            batch.detectedSourceLanguage,
            targetLanguage.code,
          );

          for (var i = 0; i < chunk.length; i++) {
            final src = chunk[i];
            if (generateTranslation &&
                !sameLang &&
                i < batch.translations.length) {
              final tr = batch.translations[i].trim();
              if (tr.isNotEmpty && tr.toLowerCase() != src.toLowerCase()) {
                translatedByText[src] = tr;
              }
            }
            if (i < batch.romanizations.length &&
                ScriptDetector.hasNonLatinScript(src)) {
              final rm = batch.romanizations[i].trim();
              if (rm.isNotEmpty) {
                romajiByText[src] = rm;
              }
            }
          }
        } on DioException catch (e) {
          if (e.type == DioExceptionType.cancel) {
            rethrow;
          }
          // ネットワーク失敗時は純粋かな行のみローカル変換フォールバックを適用
          for (final src in chunk) {
            if (generateTransliteration &&
                ScriptDetector.isPureKanaAndPunctuation(src) &&
                !romajiByText.containsKey(src)) {
              final local = KanaRomajiConverter.toRomaji(src);
              if (local.isNotEmpty) {
                romajiByText[src] = local;
              }
            }
          }
        } catch (_) {}
      }

      if (doc.videoId.trim().isNotEmpty &&
          ((generateTranslation && translatedByText.isNotEmpty) ||
              romajiByText.isNotEmpty)) {
        await _saveCachedDoc(
          cacheId,
          translations: generateTranslation ? translatedByText : const {},
          transliterations: romajiByText,
        );
      }
    }

    var changed = false;
    final updatedLines = <LyricsLine>[];
    for (final line in doc.lines) {
      final raw = line.text.trim();
      var nextTrans = line.translation;
      var nextRomaji = line.transliteration;

      if (generateTranslation &&
          (nextTrans == null || nextTrans.trim().isEmpty)) {
        final candidate = translatedByText[raw];
        if (candidate != null && candidate.isNotEmpty) {
          nextTrans = candidate;
          changed = true;
        }
      }

      if (generateTransliteration &&
          (nextRomaji == null || nextRomaji.trim().isEmpty) &&
          ScriptDetector.hasNonLatinScript(raw)) {
        var candidate = romajiByText[raw];
        if ((candidate == null || candidate.isEmpty) &&
            ScriptDetector.isPureKanaAndPunctuation(raw)) {
          candidate = KanaRomajiConverter.toRomaji(raw);
        }
        if (candidate != null && candidate.isNotEmpty) {
          nextRomaji = candidate;
          changed = true;
        }
      }

      updatedLines.add(
        line.copyWith(translation: nextTrans, transliteration: nextRomaji),
      );
    }

    if (!changed) {
      return doc;
    }
    return doc.copyWith(lines: updatedLines);
  }

  Future<_BatchResponse> _requestBatch(
    List<String> lines, {
    required TranslationTargetLanguage targetLanguage,
    CancelToken? cancelToken,
  }) async {
    final joined = lines.join(_separator);
    final url =
        'https://translate.googleapis.com/translate_a/single'
        '?client=gtx&sl=auto&tl=${Uri.encodeQueryComponent(targetLanguage.code)}'
        '&dt=t&dt=rm&q=${Uri.encodeQueryComponent(joined)}';

    final response = await _dio.get<dynamic>(url, cancelToken: cancelToken);
    final data = response.data;
    if (data is! List || data.isEmpty) {
      return const _BatchResponse();
    }

    final detectedSource = (data.length > 2 && data[2] is String)
        ? data[2] as String
        : null;
    final sentences = data[0];
    if (sentences is! List) {
      return _BatchResponse(detectedSourceLanguage: detectedSource);
    }

    final translatedBuf = StringBuffer();
    String? rawSrcTranslit;

    for (final item in sentences) {
      if (item is! List) continue;
      if (item.isNotEmpty && item[0] is String) {
        translatedBuf.write(item[0] as String);
      }
      if (item.length > 3 &&
          item[3] is String &&
          (item[3] as String).trim().isNotEmpty) {
        rawSrcTranslit = item[3] as String;
      }
    }

    final translatedParts = _splitAligned(
      translatedBuf.toString(),
      expectedCount: lines.length,
    );
    final romajiParts = rawSrcTranslit == null
        ? const <String>[]
        : _splitAligned(rawSrcTranslit, expectedCount: lines.length);

    return _BatchResponse(
      detectedSourceLanguage: detectedSource,
      translations: translatedParts,
      romanizations: romajiParts,
    );
  }

  List<String> _splitAligned(String raw, {required int expectedCount}) {
    final normalized = raw.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) return const [];
    final parts = [for (final p in normalized.split(_splitSeparator)) p.trim()];
    if (parts.length == expectedCount) {
      return parts;
    }
    return const [];
  }

  List<List<String>> _buildChunks(List<String> lines) {
    final chunks = <List<String>>[];
    var current = <String>[];
    var currentChars = 0;

    for (final line in lines) {
      final projected = currentChars + line.length + _separator.length;
      if (current.isNotEmpty && (current.length >= 16 || projected > 1100)) {
        chunks.add(current);
        current = <String>[];
        currentChars = 0;
      }
      current.add(line);
      currentChars += line.length + _separator.length;
    }
    if (current.isNotEmpty) {
      chunks.add(current);
    }
    return chunks;
  }

  bool _isSameLanguage(String? detected, String targetCode) {
    if (detected == null || detected.trim().isEmpty) return false;
    final a = detected.trim().toLowerCase().split(RegExp(r'[-_]')).first;
    final b = targetCode.trim().toLowerCase().split(RegExp(r'[-_]')).first;
    return a == b;
  }

  Future<_CachedTranslationMap?> _loadCachedDoc(String cacheId) async {
    try {
      final prefs = await _prefsFuture;
      final raw = prefs.getString('$_cachePrefix$cacheId');
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final trMap = <String, String>{};
      final rmMap = <String, String>{};
      final rawTr = decoded['translations'];
      if (rawTr is Map) {
        for (final entry in rawTr.entries) {
          if (entry.key is String && entry.value is String) {
            trMap[entry.key as String] = entry.value as String;
          }
        }
      }
      final rawRm = decoded['transliterations'];
      if (rawRm is Map) {
        for (final entry in rawRm.entries) {
          if (entry.key is String && entry.value is String) {
            rmMap[entry.key as String] = entry.value as String;
          }
        }
      }
      return _CachedTranslationMap(
        translations: trMap,
        transliterations: rmMap,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveCachedDoc(
    String cacheId, {
    required Map<String, String> translations,
    required Map<String, String> transliterations,
  }) async {
    try {
      final prefs = await _prefsFuture;
      final payload = jsonEncode({
        'translations': translations,
        'transliterations': transliterations,
      });
      await prefs.setString('$_cachePrefix$cacheId', payload);

      final index = List<String>.from(prefs.getStringList(_indexKey) ?? []);
      index.remove(cacheId);
      index.add(cacheId);
      while (index.length > maxCachedDocs) {
        final oldest = index.removeAt(0);
        await prefs.remove('$_cachePrefix$oldest');
      }
      await prefs.setStringList(_indexKey, index);
    } catch (_) {}
  }

  Future<void> clearCache() async {
    try {
      final prefs = await _prefsFuture;
      final index = prefs.getStringList(_indexKey) ?? const <String>[];
      for (final id in index) {
        await prefs.remove('$_cachePrefix$id');
      }
      await prefs.remove(_indexKey);
    } catch (_) {}
  }
}

class _BatchResponse {
  const _BatchResponse({
    this.detectedSourceLanguage,
    this.translations = const [],
    this.romanizations = const [],
  });

  final String? detectedSourceLanguage;
  final List<String> translations;
  final List<String> romanizations;
}

class _CachedTranslationMap {
  const _CachedTranslationMap({
    required this.translations,
    required this.transliterations,
  });

  final Map<String, String> translations;
  final Map<String, String> transliterations;
}
