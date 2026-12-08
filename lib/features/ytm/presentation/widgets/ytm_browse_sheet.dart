import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../player/presentation/providers/player_overlay_provider.dart';
import '../screens/ytm_collection_screen.dart';

/// アルバム・プレイリスト詳細画面（Hero サムネイル遷移対応）へ移動する。
Future<void> showYtmBrowseSheet(
  BuildContext context, {
  required String title,
  required String browseId,
  String? browseParams,
  String? artworkUrl,
  String? subtitle,
  Object? heroTag,
}) async {
  try {
    final container = ProviderScope.containerOf(context, listen: false);
    final overlay = container.read(playerOverlayControllerProvider);
    if (overlay.isVisible) {
      overlay.collapse();
    }
  } catch (_) {
    // テスト環境等で ProviderScope 外から呼ばれた場合はそのまま遷移する
  }

  await context.push(
    '/browse',
    extra: YtmCollectionRouteArgs(
      title: title,
      browseId: browseId,
      browseParams: browseParams,
      artworkUrl: artworkUrl,
      subtitle: subtitle,
      heroTag: heroTag ?? Object(),
    ),
  );
}
