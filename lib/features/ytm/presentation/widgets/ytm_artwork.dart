import 'package:material_ui/material_ui.dart';

import '../../data/ytm_innertube_client.dart';

/// アートワーク URL をプロキシ解決込みの取得先 URL へ変換する。
String? resolveEffectiveArtworkUrl(String? rawUrl) {
  final trimmed = rawUrl?.trim();
  if (trimmed == null || trimmed.isEmpty) {
    return null;
  }
  return YtmInnerTubeClient.resolveArtworkUrl(trimmed);
}

/// 背景シェーダ等向けの [ImageProvider] を返す。
ImageProvider? resolveArtworkImageProvider(String? rawUrl) {
  final effective = resolveEffectiveArtworkUrl(rawUrl);
  if (effective == null) {
    return null;
  }
  return NetworkImage(effective);
}

/// YouTube Music アートワークを安全に表示するサムネイルウィジェット。
class YtmArtwork extends StatelessWidget {
  const YtmArtwork({
    super.key,
    required this.artworkUrl,
    this.size = 52,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.fallbackIcon = Icons.music_note_rounded,
  });

  final String? artworkUrl;
  final double size;
  final BorderRadius borderRadius;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final effective = resolveEffectiveArtworkUrl(artworkUrl);

    return ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox(
        width: size,
        height: size,
        child: effective == null
            ? _ArtworkPlaceholder(size: size, icon: fallbackIcon)
            : Image.network(
                effective,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    _ArtworkPlaceholder(size: size, icon: fallbackIcon),
              ),
      ),
    );
  }
}

class _ArtworkPlaceholder extends StatelessWidget {
  const _ArtworkPlaceholder({required this.size, required this.icon});

  final double size;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.14),
            const Color(0xFFFF0033).withValues(alpha: 0.18),
            Colors.white.withValues(alpha: 0.05),
          ],
        ),
      ),
      child: Center(
        child: Icon(
          icon,
          size: (size * 0.44).clamp(16.0, 48.0),
          color: Colors.white.withValues(alpha: 0.72),
        ),
      ),
    );
  }
}
