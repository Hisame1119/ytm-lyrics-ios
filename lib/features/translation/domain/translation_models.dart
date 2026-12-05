/// 歌詞自動翻訳のターゲット言語。
enum TranslationTargetLanguage {
  ja(code: 'ja', label: '日本語'),
  en(code: 'en', label: 'English'),
  ko(code: 'ko', label: '한국어'),
  zhCn(code: 'zh-CN', label: '中文');

  const TranslationTargetLanguage({required this.code, required this.label});

  final String code;
  final String label;

  static TranslationTargetLanguage fromCode(String? code) {
    final normalized = code?.trim().toLowerCase() ?? '';
    for (final lang in TranslationTargetLanguage.values) {
      if (lang.code.toLowerCase() == normalized) {
        return lang;
      }
    }
    return TranslationTargetLanguage.ja;
  }
}
