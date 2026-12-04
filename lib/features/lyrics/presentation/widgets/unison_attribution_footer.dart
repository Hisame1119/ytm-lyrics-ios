import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/lyrics_models.dart';

/// 歌詞リスト末尾に表示するプロバイダ帰属・Unison Community License クレジットフッター。
class UnisonAttributionFooter extends StatefulWidget {
  const UnisonAttributionFooter({
    super.key,
    required this.source,
    this.attribution,
    this.confidence,
  });

  final LyricsProviderType source;
  final LyricsAttribution? attribution;
  final String? confidence;

  @override
  State<UnisonAttributionFooter> createState() =>
      _UnisonAttributionFooterState();
}

class _UnisonAttributionFooterState extends State<UnisonAttributionFooter> {
  bool _isHovered = false;

  Future<void> _openUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // テスト環境やランチャー未対応環境では無視
    }
  }

  @override
  Widget build(BuildContext context) {
    final attr = widget.attribution;
    final providerName = attr?.providerName ?? widget.source.displayName;
    final providerUrl = attr?.songPageUrl ?? attr?.providerUrl;
    final submitterName = attr?.submitterDisplayName;
    final submitterUrl = attr?.submitterProfileUrl;
    final confidence = widget.confidence;

    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 32, 6, 48),
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: AnimatedOpacity(
          opacity: _isHovered ? 0.98 : 0.60,
          duration: const Duration(milliseconds: 200),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: _isHovered ? 0.08 : 0.045),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: Colors.white.withValues(alpha: _isHovered ? 0.16 : 0.09),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.lyrics_outlined,
                        size: 16,
                        color: Colors.white.withValues(alpha: 0.78),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            Text(
                              'Lyrics provided by',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Colors.white.withValues(alpha: 0.72),
                              ),
                            ),
                            if (providerUrl != null)
                              InkWell(
                                onTap: () => _openUrl(providerUrl),
                                borderRadius: BorderRadius.circular(6),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                    vertical: 1,
                                  ),
                                  child: Text(
                                    providerName,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF93C5FD),
                                      decoration: TextDecoration.underline,
                                      decorationColor: Color(0xFF93C5FD),
                                    ),
                                  ),
                                ),
                              )
                            else
                              Text(
                                providerName,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            if (confidence != null &&
                                confidence.trim().isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'confidence: ${confidence.trim()}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.white.withValues(alpha: 0.80),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (submitterName != null && submitterName.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const SizedBox(width: 24),
                        Text(
                          'Synced by ',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.65),
                          ),
                        ),
                        if (submitterUrl != null)
                          InkWell(
                            onTap: () => _openUrl(submitterUrl),
                            borderRadius: BorderRadius.circular(6),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 2,
                                vertical: 1,
                              ),
                              child: Text(
                                submitterName,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFC4B5FD),
                                  decoration: TextDecoration.underline,
                                  decorationColor: Color(0xFFC4B5FD),
                                ),
                              ),
                            ),
                          )
                        else
                          Text(
                            submitterName,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (attr?.isUnison == true) ...[
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.only(left: 24),
                      child: Text(
                        'Unison Community License（非営利・オープンソース向け無料提供）',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.white.withValues(alpha: 0.54),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
