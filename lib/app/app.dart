import 'package:material_ui/material_ui.dart';

import '../features/lyrics/presentation/screens/lyrics_playground_screen.dart';

class YtmLyricsApp extends StatelessWidget {
  const YtmLyricsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'YTM Lyrics',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF09090D),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFF0033),
          brightness: Brightness.dark,
        ),
      ),
      home: const LyricsPlaygroundScreen(),
    );
  }
}
