import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/presentation/screens/ytm_webview_login_screen.dart';
import '../features/lyrics/presentation/screens/lyrics_playground_screen.dart';
import '../features/player/presentation/widgets/player_overlay_host.dart';
import '../features/settings/presentation/screens/settings_screen.dart';
import '../features/ytm/presentation/screens/ytm_collection_screen.dart';
import 'app_shell.dart';

/// アプリ全体の [GoRouter] 設定プロバイダ。
final appRouterProvider = Provider<GoRouter>((ref) {
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'rootNav');
  final shellNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'shellNav');

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/home',
    routes: [
      ShellRoute(
        navigatorKey: shellNavigatorKey,
        observers: [MaterialApp.createMaterialHeroController()],
        builder: (context, state, child) {
          return PlayerOverlayHost(location: state.uri.path, child: child);
        },
        routes: [
          GoRoute(
            path: '/home',
            pageBuilder: (context, state) => const NoTransitionPage<void>(
              key: ValueKey('main_tabs_page'),
              child: AppShell(targetTabIndex: 0),
            ),
          ),
          GoRoute(
            path: '/search',
            pageBuilder: (context, state) => const NoTransitionPage<void>(
              key: ValueKey('main_tabs_page'),
              child: AppShell(targetTabIndex: 1),
            ),
          ),
          GoRoute(
            path: '/library',
            pageBuilder: (context, state) => const NoTransitionPage<void>(
              key: ValueKey('main_tabs_page'),
              child: AppShell(targetTabIndex: 2),
            ),
          ),
          GoRoute(
            path: '/browse',
            pageBuilder: (context, state) {
              final args = state.extra is YtmCollectionRouteArgs
                  ? state.extra as YtmCollectionRouteArgs
                  : const YtmCollectionRouteArgs(title: 'コレクション', browseId: '');
              return CupertinoPage<void>(
                key: state.pageKey,
                child: YtmCollectionScreen(args: args),
              );
            },
          ),
          GoRoute(
            path: '/playground',
            pageBuilder: (context, state) => CupertinoPage<void>(
              key: state.pageKey,
              child: const _PlaygroundRouteScreen(),
            ),
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (context, state) => CupertinoPage<void>(
              key: state.pageKey,
              child: const SettingsScreen(),
            ),
          ),
        ],
      ),
      GoRoute(path: '/explore', redirect: (_, _) => '/search'),
      GoRoute(path: '/player', redirect: (_, _) => '/home'),
      GoRoute(
        path: '/auth/login',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => CupertinoPage<void>(
          key: state.pageKey,
          child: const YtmWebViewLoginScreen(),
        ),
      ),
    ],
  );

  ref.onDispose(router.dispose);
  return router;
});

class _PlaygroundRouteScreen extends StatelessWidget {
  const _PlaygroundRouteScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('歌詞プレイグラウンド')),
      body: const LyricsPlaygroundScreen(),
    );
  }
}
