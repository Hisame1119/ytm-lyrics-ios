/// 日本語・韓国語・CJK 文字スクリプト判定と純粋 Dart ヘボン式かな→ローマ字変換。
class ScriptDetector {
  const ScriptDetector._();

  static bool hasNonLatinScript(String text) {
    for (final code in text.runes) {
      if (_isJapaneseOrCjk(code) || _isHangul(code) || _isCyrillic(code)) {
        return true;
      }
    }
    return false;
  }

  static bool isPureKanaAndPunctuation(String text) {
    var hasKana = false;
    for (final code in text.runes) {
      if (_isHiragana(code) || _isKatakana(code)) {
        hasKana = true;
        continue;
      }
      if (_isKanji(code) || _isHangul(code) || _isCyrillic(code)) {
        return false;
      }
    }
    return hasKana;
  }

  static bool _isHiragana(int c) => c >= 0x3040 && c <= 0x309F;
  static bool _isKatakana(int c) => c >= 0x30A0 && c <= 0x30FF;
  static bool _isKanji(int c) =>
      (c >= 0x4E00 && c <= 0x9FFF) || (c >= 0x3400 && c <= 0x4DBF);
  static bool _isJapaneseOrCjk(int c) =>
      _isHiragana(c) || _isKatakana(c) || _isKanji(c);
  static bool _isHangul(int c) =>
      (c >= 0xAC00 && c <= 0xD7AF) || (c >= 0x1100 && c <= 0x11FF);
  static bool _isCyrillic(int c) => c >= 0x0400 && c <= 0x04FF;
}

/// ひらがな・カタカナ文字列をヘボン式ローマ字へ変換するローカルフォールバック。
class KanaRomajiConverter {
  const KanaRomajiConverter._();

  static const Map<String, String> _digraphs = {
    'きゃ': 'kya',
    'きゅ': 'kyu',
    'きょ': 'kyo',
    'ぎゃ': 'gya',
    'ぎゅ': 'gyu',
    'ぎょ': 'gyo',
    'しゃ': 'sha',
    'しゅ': 'shu',
    'しょ': 'sho',
    'じゃ': 'ja',
    'じゅ': 'ju',
    'じょ': 'jo',
    'ちゃ': 'cha',
    'ちゅ': 'chu',
    'ちょ': 'cho',
    'にゃ': 'nya',
    'にゅ': 'nyu',
    'にょ': 'nyo',
    'ひゃ': 'hya',
    'ひゅ': 'hyu',
    'ひょ': 'hyo',
    'びゃ': 'bya',
    'びゅ': 'byu',
    'びょ': 'byo',
    'ぴゃ': 'pya',
    'ぴゅ': 'pyu',
    'ぴょ': 'pyo',
    'みゃ': 'mya',
    'みゅ': 'myu',
    'みょ': 'myo',
    'りゃ': 'rya',
    'りゅ': 'ryu',
    'りょ': 'ryo',
    'ふぁ': 'fa',
    'ふぃ': 'fi',
    'ふぇ': 'fe',
    'ふぉ': 'fo',
    'てぃ': 'ti',
    'でぃ': 'di',
    'ゔぁ': 'va',
    'ゔぃ': 'vi',
    'ゔぇ': 've',
    'ゔぉ': 'vo',
  };

  static const Map<String, String> _monographs = {
    'あ': 'a',
    'い': 'i',
    'う': 'u',
    'え': 'e',
    'お': 'o',
    'ぁ': 'a',
    'ぃ': 'i',
    'ぅ': 'u',
    'ぇ': 'e',
    'ぉ': 'o',
    'か': 'ka',
    'き': 'ki',
    'く': 'ku',
    'け': 'ke',
    'こ': 'ko',
    'が': 'ga',
    'ぎ': 'gi',
    'ぐ': 'gu',
    'げ': 'ge',
    'ご': 'go',
    'さ': 'sa',
    'し': 'shi',
    'す': 'su',
    'せ': 'se',
    'そ': 'so',
    'ざ': 'za',
    'じ': 'ji',
    'ず': 'zu',
    'ぜ': 'ze',
    'ぞ': 'zo',
    'た': 'ta',
    'ち': 'chi',
    'つ': 'tsu',
    'て': 'te',
    'と': 'to',
    'だ': 'da',
    'ぢ': 'ji',
    'づ': 'zu',
    'で': 'de',
    'ど': 'do',
    'な': 'na',
    'に': 'ni',
    'ぬ': 'nu',
    'ね': 'ne',
    'の': 'no',
    'は': 'ha',
    'ひ': 'hi',
    'ふ': 'fu',
    'へ': 'he',
    'ほ': 'ho',
    'ば': 'ba',
    'び': 'bi',
    'ぶ': 'bu',
    'べ': 'be',
    'ぼ': 'bo',
    'ぱ': 'pa',
    'ぴ': 'pi',
    'ぷ': 'pu',
    'ぺ': 'pe',
    'ぽ': 'po',
    'ま': 'ma',
    'み': 'mi',
    'む': 'mu',
    'め': 'me',
    'も': 'mo',
    'や': 'ya',
    'ゆ': 'yu',
    'よ': 'yo',
    'ゃ': 'ya',
    'ゅ': 'yu',
    'ょ': 'yo',
    'ら': 'ra',
    'り': 'ri',
    'る': 'ru',
    'れ': 're',
    'ろ': 'ro',
    'わ': 'wa',
    'を': 'o',
    'ゔ': 'v',
  };

  static String toRomaji(String input) {
    final normalized = _katakanaToHiragana(input);
    final out = StringBuffer();
    var i = 0;

    while (i < normalized.length) {
      final ch = normalized[i];

      if (ch == 'っ') {
        final next = _peekRomaji(normalized, i + 1);
        if (next != null && next.isNotEmpty) {
          final c = next[0];
          if (_isConsonant(c)) {
            out.write(next.startsWith('ch') ? 't' : c);
          }
        }
        i++;
        continue;
      }

      if (ch == 'ん') {
        final next = _peekRomaji(normalized, i + 1);
        if (next != null && next.isNotEmpty && 'aiueoy'.contains(next[0])) {
          out.write("n'");
        } else {
          out.write('n');
        }
        i++;
        continue;
      }

      if (ch == 'ー') {
        final current = out.toString();
        if (current.isNotEmpty) {
          final last = current[current.length - 1];
          if ('aiueo'.contains(last)) {
            out.write(last);
          }
        }
        i++;
        continue;
      }

      if (i + 1 < normalized.length) {
        final pair = normalized.substring(i, i + 2);
        final di = _digraphs[pair];
        if (di != null) {
          out.write(di);
          i += 2;
          continue;
        }
      }

      final mono = _monographs[ch];
      if (mono != null) {
        out.write(mono);
        i++;
        continue;
      }

      out.write(ch);
      i++;
    }

    return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _katakanaToHiragana(String input) {
    final out = StringBuffer();
    for (final code in input.runes) {
      if (code >= 0x30A1 && code <= 0x30F6) {
        out.writeCharCode(code - 0x60);
      } else if (code == 0x3000) {
        out.write(' ');
      } else {
        out.writeCharCode(code);
      }
    }
    return out.toString();
  }

  static String? _peekRomaji(String normalized, int index) {
    if (index >= normalized.length) return null;
    if (index + 1 < normalized.length) {
      final pair = normalized.substring(index, index + 2);
      final di = _digraphs[pair];
      if (di != null) return di;
    }
    return _monographs[normalized[index]];
  }

  static bool _isConsonant(String ch) =>
      !'aiueo'.contains(ch) && RegExp(r'[a-z]').hasMatch(ch);
}
