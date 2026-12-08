import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/player/presentation/providers/player_overlay_provider.dart';
import '../features/player/presentation/providers/player_providers.dart';
import '../features/ytm/presentation/screens/home_screen.dart';
import '../features/ytm/presentation/screens/library_screen.dart';
import '../features/ytm/presentation/screens/search_screen.dart';
import 'ui_motion.dart';

/// 横スワイプ連動の 3 タブ（ホーム・検索・ライブラリ）統合シェル。
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.targetTabIndex});

  final int targetTabIndex;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  static const List<String> _tabPaths = ['/home', '/search', '/library'];

  late final PageController _pageController;
  bool _isSyncingPage = false;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: widget.targetTabIndex);
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetTabIndex != widget.targetTabIndex &&
        _pageController.hasClients) {
      final currentPage = _pageController.page?.round();
      if (currentPage == widget.targetTabIndex) return;
      _isSyncingPage = true;
      _pageController
          .animateToPage(
            widget.targetTabIndex,
            duration: AppMotion.medium,
            curve: AppMotion.standard,
          )
          .whenComplete(() {
            _isSyncingPage = false;
          });
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasTrack = ref.watch(
      playerControllerProvider.select((s) => s.currentTrack != null),
    );

    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: PageView(
              controller: _pageController,
              onPageChanged: (index) {
                if (_isSyncingPage) return;
                if (index != widget.targetTabIndex &&
                    index >= 0 &&
                    index < _tabPaths.length) {
                  context.go(_tabPaths[index]);
                }
              },
              children: const [
                _KeepAliveTab(child: HomeScreen()),
                _KeepAliveTab(child: SearchScreen()),
                _KeepAliveTab(child: LibraryScreen()),
              ],
            ),
          ),
          AnimatedContainer(
            duration: AppMotion.fast,
            height: hasTrack ? PlayerArtworkLayout.miniPlayerHeight : 0,
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        height: PlayerArtworkLayout.mainNavBarHeight,
        selectedIndex: widget.targetTabIndex.clamp(0, 2),
        backgroundColor: const Color(0xFF0E0E13),
        indicatorColor: const Color(0xFFFF0033).withValues(alpha: 0.24),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
        onDestinationSelected: (index) {
          if (index == 1) {
            ref.read(searchTabFocusTriggerProvider.notifier).trigger();
          }
          if (index != widget.targetTabIndex &&
              index >= 0 &&
              index < _tabPaths.length) {
            context.go(_tabPaths[index]);
          }
        },
        destinations: const [
          NavigationDestination(
            key: Key('nav_tab_home'),
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'ホーム',
            tooltip: 'ホーム',
          ),
          NavigationDestination(
            key: Key('nav_tab_search'),
            icon: Icon(Icons.search_outlined),
            selectedIcon: Icon(Icons.search_rounded),
            label: '検索',
            tooltip: '検索',
          ),
          NavigationDestination(
            key: Key('nav_tab_library'),
            icon: Icon(Icons.library_music_outlined),
            selectedIcon: Icon(Icons.library_music_rounded),
            label: 'ライブラリ',
            tooltip: 'ライブラリ',
          ),
        ],
      ),
    );
  }
}

class _KeepAliveTab extends StatefulWidget {
  const _KeepAliveTab({required this.child});

  final Widget child;

  @override
  State<_KeepAliveTab> createState() => _KeepAliveTabState();
}

class _KeepAliveTabState extends State<_KeepAliveTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
