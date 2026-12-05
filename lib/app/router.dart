import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/presentation/screens/ytm_webview_login_screen.dart';
import '../features/lyrics/presentation/screens/lyrics_playground_screen.dart';
import '../features/player/presentation/screens/full_screen_player_screen.dart';
import '../features/settings/presentation/screens/settings_screen.dart';
import '../features/ytm/presentation/screens/explore_screen.dart';
import '../features/ytm/presentation/screens/home_screen.dart';
import '../features/ytm/presentation/screens/library_screen.dart';
import '../features/ytm/presentation/screens/search_screen.dart';
import 'app_shell.dart';
import 'ui_motion.dart';

/// アプリ全体の [GoRouter] 設定プロバイダ。
final appRouterProvider = Provider<GoRouter>((ref) {
  final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'rootNav');

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/home',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/explore',
                builder: (context, state) => const ExploreScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/library',
                builder: (context, state) => const LibraryScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/search',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) {
          return CustomTransitionPage<void>(
            key: state.pageKey,
            transitionDuration: const Duration(milliseconds: 240),
            reverseTransitionDuration: const Duration(milliseconds: 200),
            child: const SearchScreen(),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
                  final curved = CurvedAnimation(
                    parent: animation,
                    curve: AppMotion.standard,
                    reverseCurve: AppMotion.exit,
                  );
                  return FadeTransition(
                    opacity: curved,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.04),
                        end: Offset.zero,
                      ).animate(curved),
                      child: ScaleTransition(
                        scale: Tween<double>(
                          begin: 0.985,
                          end: 1.0,
                        ).animate(curved),
                        child: child,
                      ),
                    ),
                  );
                },
          );
        },
      ),
      GoRoute(
        path: '/player',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) {
          return CustomTransitionPage<void>(
            key: state.pageKey,
            transitionDuration: const Duration(milliseconds: 340),
            reverseTransitionDuration: const Duration(milliseconds: 250),
            child: const FullScreenPlayerScreen(),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
                  final curved = CurvedAnimation(
                    parent: animation,
                    curve: AppMotion.standard,
                    reverseCurve: AppMotion.exit,
                  );
                  return FadeTransition(
                    opacity: Tween<double>(
                      begin: 0.65,
                      end: 1.0,
                    ).animate(curved),
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.92),
                        end: Offset.zero,
                      ).animate(curved),
                      child: child,
                    ),
                  );
                },
          );
        },
      ),
      GoRoute(
        path: '/playground',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => _buildFadeSlidePage(
          key: state.pageKey,
          child: const _PlaygroundRouteScreen(),
          duration: const Duration(milliseconds: 260),
        ),
      ),
      GoRoute(
        path: '/settings',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => _buildFadeSlidePage(
          key: state.pageKey,
          child: const SettingsScreen(),
        ),
      ),
      GoRoute(
        path: '/auth/login',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) => _buildFadeSlidePage(
          key: state.pageKey,
          child: const YtmWebViewLoginScreen(),
        ),
      ),
    ],
  );

  ref.onDispose(router.dispose);
  return router;
});

CustomTransitionPage<void> _buildFadeSlidePage({
  required LocalKey key,
  required Widget child,
  Duration duration = const Duration(milliseconds: 240),
}) {
  return CustomTransitionPage<void>(
    key: key,
    transitionDuration: duration,
    reverseTransitionDuration: const Duration(milliseconds: 200),
    child: child,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: AppMotion.standard,
        reverseCurve: AppMotion.exit,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.04),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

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
