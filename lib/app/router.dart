import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/lyrics/presentation/screens/lyrics_playground_screen.dart';
import '../features/player/presentation/screens/full_screen_player_screen.dart';
import '../features/ytm/presentation/screens/explore_screen.dart';
import '../features/ytm/presentation/screens/home_screen.dart';
import '../features/ytm/presentation/screens/library_screen.dart';
import '../features/ytm/presentation/screens/search_screen.dart';
import 'app_shell.dart';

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
        builder: (context, state) => const SearchScreen(),
      ),
      GoRoute(
        path: '/player',
        parentNavigatorKey: rootNavigatorKey,
        pageBuilder: (context, state) {
          return CustomTransitionPage<void>(
            key: state.pageKey,
            child: const FullScreenPlayerScreen(),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
                  final curved = CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                    reverseCurve: Curves.easeInCubic,
                  );
                  return SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 1),
                      end: Offset.zero,
                    ).animate(curved),
                    child: child,
                  );
                },
          );
        },
      ),
      GoRoute(
        path: '/playground',
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const _PlaygroundRouteScreen(),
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
