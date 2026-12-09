import 'dart:ui' show lerpDouble;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/ui_motion.dart';
import '../../../ytm/presentation/widgets/ytm_artwork.dart';
import '../providers/player_overlay_provider.dart';
import '../providers/player_providers.dart';
import '../screens/full_screen_player_screen.dart';
import 'mini_player.dart';

/// ルート全体の上でミニプレイヤー・全画面プレイヤー・サムネイル飛行遷移を一元管理するホスト。
class PlayerOverlayHost extends ConsumerStatefulWidget {
  const PlayerOverlayHost({
    super.key,
    required this.location,
    required this.child,
  });

  final String location;
  final Widget child;

  @override
  ConsumerState<PlayerOverlayHost> createState() => _PlayerOverlayHostState();
}

class _PlayerOverlayHostState extends ConsumerState<PlayerOverlayHost>
    with SingleTickerProviderStateMixin {
  final GlobalKey _hostKey = GlobalKey();
  late final AnimationController _expandController;
  late final PlayerOverlayController _overlayController;

  @override
  void initState() {
    super.initState();
    _expandController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
    _overlayController = ref.read(playerOverlayControllerProvider)
      ..attach(_expandController);
  }

  @override
  void dispose() {
    _overlayController.detach(_expandController);
    _expandController.dispose();
    super.dispose();
  }

  Rect? _toHostRect(Rect? globalRect) {
    if (globalRect == null) return null;
    final box = _hostKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return globalRect;
    final localTopLeft = box.globalToLocal(globalRect.topLeft);
    return localTopLeft & globalRect.size;
  }

  @override
  Widget build(BuildContext context) {
    final overlay = ref.watch(playerOverlayControllerProvider);
    final currentTrack = ref.watch(
      playerControllerProvider.select((s) => s.currentTrack),
    );
    final isMainTabRoute =
        widget.location == '/home' ||
        widget.location == '/search' ||
        widget.location == '/library';

    if (currentTrack == null && _expandController.value > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            ref.read(playerControllerProvider).currentTrack == null &&
            _expandController.value > 0) {
          _expandController.value = 0.0;
        }
      });
    }

    return LayoutBuilder(
      key: _hostKey,
      builder: (context, constraints) {
        final viewportSize = Size(constraints.maxWidth, constraints.maxHeight);
        final safePadding = MediaQuery.paddingOf(context);

        return AnimatedBuilder(
          animation: Listenable.merge([_expandController, overlay]),
          builder: (context, child) {
            final progress = _expandController.value.clamp(0.0, 1.0);
            final curved = AppMotion.standard.transform(progress);
            final miniOpacity = (1.0 - (progress / 0.28)).clamp(0.0, 1.0);
            final miniBottom = PlayerArtworkLayout.computeMiniBottom(
              safePadding: safePadding,
              isMainTabRoute: isMainTabRoute,
            );

            final miniArtRect = PlayerArtworkLayout.computeMiniArtworkRect(
              viewportSize: viewportSize,
              safePadding: safePadding,
              isMainTabRoute: isMainTabRoute,
            );
            final expandedArtRect =
                PlayerArtworkLayout.computeExpandedArtworkRect(
                  viewportSize: viewportSize,
                  safePadding: safePadding,
                  showLyrics: overlay.showLyrics,
                );

            final sourceRect = _toHostRect(overlay.flightSourceRect);
            final startRect = sourceRect ?? miniArtRect;
            final startRadius = sourceRect != null
                ? overlay.flightSourceRadius
                : 10.0;
            final endRadius = (!overlay.showLyrics || viewportSize.width >= 840)
                ? 16.0
                : 9.0;

            final flyingRect = Rect.lerp(startRect, expandedArtRect, curved)!;
            final flyingRadius = lerpDouble(startRadius, endRadius, curved)!;
            final sheetSlideY =
                (1.0 - curved) *
                (viewportSize.height -
                        miniBottom -
                        PlayerArtworkLayout.miniPlayerHeight)
                    .clamp(0.0, viewportSize.height);
            final sheetTopRadius = lerpDouble(24.0, 0.0, curved)!;

            return PopScope(
              canPop: currentTrack == null || !overlay.isExpanded,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop && currentTrack != null && overlay.isExpanded) {
                  overlay.collapse();
                }
              },
              child: Stack(
                children: [
                  ExcludeSemantics(
                    excluding: progress >= 0.99,
                    child: IgnorePointer(
                      ignoring: progress > 0.05,
                      child: Transform.scale(
                        scale: 1.0 - (0.035 * curved),
                        alignment: Alignment.center,
                        child: child!,
                      ),
                    ),
                  ),
                  if (currentTrack != null && progress < 1.0 && !isMainTabRoute)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height:
                          miniBottom +
                          PlayerArtworkLayout.miniPlayerHeight +
                          36.0,
                      child: IgnorePointer(
                        child: Opacity(
                          opacity: miniOpacity,
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color(0x00000000),
                                  Color(0xBD030306),
                                  Color(0xF0030306),
                                ],
                                stops: [0.0, 0.55, 1.0],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (currentTrack != null && progress < 1.0)
                    Positioned(
                      key: const ValueKey('overlay_mini_player'),
                      left: 0,
                      right: 0,
                      bottom: miniBottom,
                      child: IgnorePointer(
                        ignoring: progress > 0.1,
                        child: Opacity(
                          opacity: miniOpacity,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: PlayerArtworkLayout
                                    .floatingHorizontalMargin,
                              ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth:
                                      PlayerArtworkLayout.floatingMaxWidth,
                                ),
                                child: MiniPlayer(hideArtwork: progress > 0.0),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (currentTrack != null && progress > 0.0)
                    Positioned.fill(
                      key: const ValueKey('overlay_full_player'),
                      child: IgnorePointer(
                        ignoring: progress < 0.05,
                        child: Transform.translate(
                          offset: Offset(0, sheetSlideY),
                          child: ClipRRect(
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(sheetTopRadius),
                            ),
                            child: Opacity(
                              opacity: (progress / 0.25).clamp(0.0, 1.0),
                              child: Builder(
                                builder: (innerContext) {
                                  final media = MediaQuery.of(innerContext);
                                  return MediaQuery(
                                    data: media.copyWith(
                                      padding: media.padding.copyWith(
                                        top: media.padding.top * curved,
                                      ),
                                    ),
                                    child: FullScreenPlayerScreen(
                                      hideActiveArtwork: progress < 1.0,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (currentTrack != null && progress > 0.0 && progress < 1.0)
                    Positioned.fromRect(
                      key: const ValueKey('overlay_flying_artwork'),
                      rect: flyingRect,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(flyingRadius),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.48),
                                blurRadius: 20 * curved + 4,
                                offset: Offset(0, 8 * curved),
                              ),
                            ],
                          ),
                          child: YtmArtwork(
                            artworkUrl: currentTrack.artworkUrl,
                            size: flyingRect.width,
                            networkSize: 544,
                            borderRadius: BorderRadius.circular(flyingRadius),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
          child: widget.child,
        );
      },
    );
  }
}
