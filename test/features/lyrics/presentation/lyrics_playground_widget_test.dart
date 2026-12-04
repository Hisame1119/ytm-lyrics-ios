import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ytm_lyrics_ios/app/app.dart';
import 'package:ytm_lyrics_ios/features/lyrics/presentation/screens/lyrics_playground_screen.dart';
import 'package:ytm_lyrics_ios/features/lyrics/presentation/widgets/lyrics_view.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildPlaygroundApp() {
    return ProviderScope(
      child: MaterialApp(
        themeMode: ThemeMode.dark,
        darkTheme: buildYtmDarkTheme(),
        home: const LyricsPlaygroundScreen(),
      ),
    );
  }

  testWidgets('displays demo TTML track, Unison attribution, and controls', (
    tester,
  ) async {
    await tester.pumpWidget(buildPlaygroundApp());
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Midnight Neon Horizon'), findsOneWidget);
    expect(find.text('Unison · 単語・音節同期'), findsOneWidget);

    // 末尾フッターの Unison クレジットを確認するため下端までスクロール
    final lyricsScrollable = find.descendant(
      of: find.byType(LyricsView),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('HisameCurator'),
      250,
      scrollable: lyricsScrollable,
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Unison'), findsWidgets);
    expect(find.text('HisameCurator'), findsOneWidget);

    // オフセットパネル表示と調整操作
    await tester.tap(find.byTooltip('タイミングオフセット調整'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('オフセット: 0ms'), findsOneWidget);

    await tester.tap(find.text('+50ms'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('オフセット: +50ms'), findsOneWidget);

    // 横スクロール領域をスクロールして Instrumental デモトラックへ切り替え
    final chipsScrollable = find.descendant(
      of: find.byType(ListView).first,
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('Instrumental (歌唱なし)'),
      120,
      scrollable: chipsScrollable,
    );
    await tester.ensureVisible(find.text('Instrumental (歌唱なし)'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Instrumental (歌唱なし)'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('インストゥルメンタル楽曲'), findsOneWidget);

    // 省電力モード切替
    await tester.tap(find.byTooltip('省電力モード'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(Icons.battery_saver_rounded), findsOneWidget);
  });

  testWidgets('renders mobile vertical layout at 390x844 without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(buildPlaygroundApp());
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull);
    expect(find.text('Midnight Neon Horizon'), findsOneWidget);
    expect(find.text('Unison · 単語・音節同期'), findsOneWidget);
    expect(find.byTooltip('翻訳表示'), findsOneWidget);
    expect(find.byTooltip('前のデモ'), findsOneWidget);
  });
}
