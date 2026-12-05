import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/player/presentation/widgets/mini_player.dart';
import 'ui_motion.dart';

/// 3 タブ（ホーム・探索・ライブラリ）と常駐ミニプレイヤーを統合するアプリシェル。
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with SingleTickerProviderStateMixin {
  late final AnimationController _tabController;
  late final Animation<double> _tabFade;
  late final Animation<Offset> _tabSlide;

  @override
  void initState() {
    super.initState();
    _tabController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: 1.0,
    );
    final curved = CurvedAnimation(
      parent: _tabController,
      curve: AppMotion.standard,
    );
    _tabFade = Tween<double>(begin: 0.84, end: 1.0).animate(curved);
    _tabSlide = Tween<Offset>(
      begin: const Offset(0, 0.015),
      end: Offset.zero,
    ).animate(curved);
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.navigationShell.currentIndex !=
            widget.navigationShell.currentIndex &&
        !MediaQuery.disableAnimationsOf(context)) {
      _tabController.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: FadeTransition(
              opacity: _tabFade,
              child: SlideTransition(
                position: _tabSlide,
                child: widget.navigationShell,
              ),
            ),
          ),
          const MiniPlayer(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: widget.navigationShell.currentIndex,
        backgroundColor: const Color(0xFF0E0E13),
        indicatorColor: const Color(0xFFFF0033).withValues(alpha: 0.24),
        onDestinationSelected: (index) {
          widget.navigationShell.goBranch(
            index,
            initialLocation: index == widget.navigationShell.currentIndex,
          );
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'ホーム',
          ),
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore_rounded),
            label: '探索',
          ),
          NavigationDestination(
            icon: Icon(Icons.library_music_outlined),
            selectedIcon: Icon(Icons.library_music_rounded),
            label: 'ライブラリ',
          ),
        ],
      ),
    );
  }
}
