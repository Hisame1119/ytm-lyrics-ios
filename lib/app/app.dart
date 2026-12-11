import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/update/presentation/widgets/update_check_host.dart';
import 'frame_timing_overlay.dart';
import 'orientation_policy_host.dart';
import 'router.dart';

ThemeData buildYtmDarkTheme() {
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: const Color(0xFF030306),
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFF030306),
      foregroundColor: Colors.white,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFFFF0033),
      brightness: Brightness.dark,
      surface: const Color(0xFF09090D),
    ),
  );
}

class YtmLyricsApp extends ConsumerWidget {
  const YtmLyricsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    return MaterialApp.router(
      title: 'Kotone',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: buildYtmDarkTheme(),
      routerConfig: router,
      builder: (context, child) {
        return OrientationPolicyHost(
          child: UpdateCheckHost(
            child: Stack(children: [?child, const FrameTimingOverlay()]),
          ),
        );
      },
    );
  }
}
