import 'package:material_ui/material_ui.dart';

import '../../data/ytm_innertube_client.dart';
import '../../data/ytm_innertube_parser.dart';

/// アートワーク URL を表示サイズに応じた解像度バケット・プロキシ解決込みの URL へ変換する。
String? resolveSizedArtworkUrl(String? rawUrl, {double? targetSize}) {
  final trimmed = rawUrl?.trim();
  if (trimmed == null || trimmed.isEmpty) {
    return null;
  }
  final bucket = switch (targetSize) {
    null => null,
    <= 80 => 160,
    <= 200 => 360,
    _ => 544,
  };
  final normalized = bucket == null
      ? trimmed
      : YtmInnerTubeParser.upscaleThumbnailUrl(trimmed, targetSize: bucket);
  return YtmInnerTubeClient.resolveArtworkUrl(normalized);
}

/// アートワーク URL をプロキシ解決込みの取得先 URL へ変換する。
String? resolveEffectiveArtworkUrl(String? rawUrl) {
  return resolveSizedArtworkUrl(rawUrl);
}

/// 4:3 レターボックス黒帯を含みやすい ytimg 静的サムネイルかどうかを判定する。
bool isLetterboxedYtimgThumbnail(String? rawUrl) {
  final trimmed = rawUrl?.trim();
  if (trimmed == null || trimmed.isEmpty) {
    return false;
  }
  final uri = Uri.tryParse(
    trimmed.startsWith('//') ? 'https:$trimmed' : trimmed,
  );
  if (uri == null) {
    return false;
  }
  final host = uri.host.toLowerCase();
  if (host != 'ytimg.com' && !host.endsWith('.ytimg.com')) {
    return false;
  }
  final path = uri.path.toLowerCase();
  return RegExp(r'/(?:hq|sd)?default\.(?:jpg|webp)$').hasMatch(path);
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
    this.networkSize,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.fallbackIcon = Icons.music_note_rounded,
  });

  final String? artworkUrl;
  final double size;
  final double? networkSize;
  final BorderRadius borderRadius;
  final IconData fallbackIcon;

  @override
  Widget build(BuildContext context) {
    final effective = resolveSizedArtworkUrl(
      artworkUrl,
      targetSize: networkSize ?? size,
    );
    final cropLetterbox = isLetterboxedYtimgThumbnail(artworkUrl);

    return ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _ArtworkPlaceholder(size: size, icon: fallbackIcon),
            if (effective != null)
              Transform.scale(
                scale: cropLetterbox ? 1.36 : 1.0,
                child: Image.network(
                  effective,
                  width: size,
                  height: size,
                  cacheHeight:
                      ((size * (cropLetterbox ? 1.36 : 1.0)) *
                              (MediaQuery.maybeOf(context)?.devicePixelRatio ??
                                  2.0))
                          .round()
                          .clamp(64, 1080),
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  frameBuilder:
                      (context, child, frame, wasSynchronouslyLoaded) {
                        if (wasSynchronouslyLoaded) {
                          return child;
                        }
                        return AnimatedOpacity(
                          opacity: frame == null ? 0.0 : 1.0,
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOut,
                          child: child,
                        );
                      },
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
          ],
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
