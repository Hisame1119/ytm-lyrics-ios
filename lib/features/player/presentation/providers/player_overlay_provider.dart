import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/ui_motion.dart';

/// プレイヤー遷移時にミニ・展開・歌詞表示で一致させるアートワーク配置定数・座標計算。
class PlayerArtworkLayout {
  const PlayerArtworkLayout._();

  static const double floatingHorizontalMargin = 14.0;
  static const double floatingMaxWidth = 520.0;
  static const double floatingNavHeight = 58.0;
  static const double floatingNavBottomMargin = 10.0;
  static const double floatingMiniGap = 8.0;
  static const double miniPlayerHeight = 58.0;
  static const double miniArtworkSize = 40.0;
  static const double miniArtworkLeftPadding = 10.0;
  static const double mainNavBarHeight =
      floatingNavHeight + floatingNavBottomMargin;
  static const double artworkHeaderHeight = 40.0;
  static const double headerHeight = 56.0;

  static double floatingBottomInset({
    required bool isMainTabRoute,
    required bool hasTrack,
  }) {
    if (isMainTabRoute && hasTrack) {
      return floatingNavBottomMargin +
          floatingNavHeight +
          floatingMiniGap +
          miniPlayerHeight +
          16.0;
    }
    if (isMainTabRoute && !hasTrack) {
      return floatingNavBottomMargin + floatingNavHeight + 16.0;
    }
    if (!isMainTabRoute && hasTrack) {
      return floatingNavBottomMargin + miniPlayerHeight + 16.0;
    }
    return 28.0;
  }

  static double computeMiniBottom({
    required EdgeInsets safePadding,
    required bool isMainTabRoute,
  }) {
    if (isMainTabRoute) {
      return safePadding.bottom +
          floatingNavBottomMargin +
          floatingNavHeight +
          floatingMiniGap;
    }
    return safePadding.bottom + floatingNavBottomMargin;
  }

  static Rect computeMiniContainerRect({
    required Size viewportSize,
    required EdgeInsets safePadding,
    required bool isMainTabRoute,
  }) {
    final pillWidth = math.min(
      math.max(0.0, viewportSize.width - floatingHorizontalMargin * 2),
      floatingMaxWidth,
    );
    final left = (viewportSize.width - pillWidth) / 2;
    final bottom = computeMiniBottom(
      safePadding: safePadding,
      isMainTabRoute: isMainTabRoute,
    );
    final top = viewportSize.height - bottom - miniPlayerHeight;
    return Rect.fromLTWH(left, top, pillWidth, miniPlayerHeight);
  }

  static double computeExpandedArtworkTopGap({
    required Size viewportSize,
    required EdgeInsets safePadding,
    required double artworkSize,
  }) {
    final available =
        viewportSize.height - safePadding.vertical - artworkHeaderHeight;
    final extra = available - artworkSize - 300.0;
    return (extra * 0.35).clamp(8.0, 36.0);
  }

  static double computeExpandedArtworkSize(
    Size viewportSize, {
    required bool isWide,
    required bool showLyrics,
  }) {
    if (!isWide) {
      if (showLyrics) {
        return 40.0;
      }
      return math
          .min(viewportSize.width - 44, viewportSize.height * 0.43)
          .clamp(200.0, 360.0);
    }
    if (showLyrics) {
      return math
          .min((viewportSize.width * 5 / 11) - 56, viewportSize.height * 0.36)
          .clamp(150.0, 280.0);
    }
    return math
        .min(viewportSize.width - 64, viewportSize.height * 0.36)
        .clamp(170.0, 290.0);
  }

  static Rect computeExpandedArtworkRect({
    required Size viewportSize,
    required EdgeInsets safePadding,
    required bool showLyrics,
  }) {
    final isWide = viewportSize.width >= 840;
    if (!isWide) {
      if (showLyrics) {
        return Rect.fromLTWH(60.0, safePadding.top + 8.0, 40.0, 40.0);
      }
      final artSize = computeExpandedArtworkSize(
        viewportSize,
        isWide: false,
        showLyrics: false,
      );
      final topGap = computeExpandedArtworkTopGap(
        viewportSize: viewportSize,
        safePadding: safePadding,
        artworkSize: artSize,
      );
      return Rect.fromLTWH(
        (viewportSize.width - artSize) / 2,
        safePadding.top + artworkHeaderHeight + topGap,
        artSize,
        artSize,
      );
    }

    if (showLyrics) {
      final leftColW = viewportSize.width * 5 / 11;
      final artSize = computeExpandedArtworkSize(
        viewportSize,
        isWide: true,
        showLyrics: true,
      );
      return Rect.fromLTWH(
        (leftColW - artSize) / 2,
        safePadding.top + artworkHeaderHeight + 20.0,
        artSize,
        artSize,
      );
    }

    final artSize = computeExpandedArtworkSize(
      viewportSize,
      isWide: true,
      showLyrics: false,
    );
    return Rect.fromLTWH(
      (viewportSize.width - artSize) / 2,
      safePadding.top + artworkHeaderHeight + 16.0,
      artSize,
      artSize,
    );
  }

  static Rect computeMiniArtworkRect({
    required Size viewportSize,
    required EdgeInsets safePadding,
    required bool isMainTabRoute,
  }) {
    final box = computeMiniContainerRect(
      viewportSize: viewportSize,
      safePadding: safePadding,
      isMainTabRoute: isMainTabRoute,
    );
    return Rect.fromLTWH(
      box.left + miniArtworkLeftPadding,
      box.top + (miniPlayerHeight - miniArtworkSize) / 2,
      miniArtworkSize,
      miniArtworkSize,
    );
  }
}

/// ミニプレイヤーと全画面プレイヤー間のインタラクティブ開閉・歌詞表示状態を管理するコントローラ。
class PlayerOverlayController extends ChangeNotifier {
  AnimationController? _controller;
  bool _showLyrics = false;
  Rect? _flightSourceRect;
  double _flightSourceRadius = 8.0;
  int? _pendingDrawerTab;

  double get progress => _controller?.value ?? 0.0;

  bool get isExpanded => progress > 0.5;

  bool get isVisible => progress > 0.0;

  bool get showLyrics => _showLyrics;

  Rect? get flightSourceRect => _flightSourceRect;

  double get flightSourceRadius => _flightSourceRadius;

  int? get pendingDrawerTab => _pendingDrawerTab;

  void attach(AnimationController controller) {
    if (_controller == controller) return;
    _controller?.removeStatusListener(_handleStatusChanged);
    _controller = controller;
    controller.addStatusListener(_handleStatusChanged);
  }

  void detach(AnimationController controller) {
    if (_controller != controller) return;
    controller.removeStatusListener(_handleStatusChanged);
    _controller = null;
  }

  void _handleStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      if (_flightSourceRect != null) {
        _flightSourceRect = null;
        notifyListeners();
      }
    }
  }

  /// 全画面プレイヤーを開く（タップ元サムネイル矩形が渡された場合はそこから飛行遷移する）。
  void expand({
    Rect? fromArtworkRect,
    double fromRadius = 8.0,
    bool? showLyrics,
    int? openDrawerTab,
  }) {
    FocusManager.instance.primaryFocus?.unfocus();
    _flightSourceRect = fromArtworkRect;
    _flightSourceRadius = fromRadius;
    if (showLyrics != null) {
      _showLyrics = showLyrics;
    }
    if (openDrawerTab != null) {
      _pendingDrawerTab = openDrawerTab;
    }
    notifyListeners();
    _controller?.animateTo(
      1.0,
      duration: const Duration(milliseconds: 380),
      curve: AppMotion.standard,
    );
  }

  /// 全画面プレイヤーをミニプレイヤーへ格納する。
  void collapse() {
    _flightSourceRect = null;
    _pendingDrawerTab = null;
    notifyListeners();
    _controller?.animateTo(
      0.0,
      duration: const Duration(milliseconds: 300),
      curve: AppMotion.standard,
    );
  }

  void toggleLyrics() {
    _showLyrics = !_showLyrics;
    notifyListeners();
  }

  void setShowLyrics(bool value) {
    if (_showLyrics == value) return;
    _showLyrics = value;
    notifyListeners();
  }

  int? consumePendingDrawerTab() {
    final tab = _pendingDrawerTab;
    _pendingDrawerTab = null;
    return tab;
  }

  void dragUpdate(double deltaDy, double viewportHeight) {
    final c = _controller;
    if (c == null) return;
    _flightSourceRect = null;
    final safeHeight = math.max(viewportHeight, 1.0);
    c.value = (c.value - deltaDy / safeHeight).clamp(0.0, 1.0);
  }

  void dragEnd(double velocityDy) {
    final c = _controller;
    if (c == null) return;
    final shouldExpand =
        velocityDy < -320 || (velocityDy <= 320 && progress > 0.32);
    if (shouldExpand) {
      FocusManager.instance.primaryFocus?.unfocus();
      c.animateTo(
        1.0,
        duration: const Duration(milliseconds: 260),
        curve: AppMotion.standard,
      );
    } else {
      _pendingDrawerTab = null;
      c.animateTo(
        0.0,
        duration: const Duration(milliseconds: 220),
        curve: AppMotion.standard,
      );
    }
  }

  @override
  void dispose() {
    _controller?.removeStatusListener(_handleStatusChanged);
    _controller = null;
    super.dispose();
  }
}

final playerOverlayControllerProvider = Provider<PlayerOverlayController>((
  ref,
) {
  final controller = PlayerOverlayController();
  ref.onDispose(controller.dispose);
  return controller;
});

class SearchTabFocusTrigger extends Notifier<int> {
  @override
  int build() => 0;

  void trigger() => state++;
}

final searchTabFocusTriggerProvider =
    NotifierProvider<SearchTabFocusTrigger, int>(SearchTabFocusTrigger.new);
