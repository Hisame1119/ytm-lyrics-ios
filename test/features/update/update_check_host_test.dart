import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ytm_lyrics_ios/app/router.dart';
import 'package:ytm_lyrics_ios/features/update/data/update_checker.dart';
import 'package:ytm_lyrics_ios/features/update/domain/update_models.dart';
import 'package:ytm_lyrics_ios/features/update/presentation/providers/update_providers.dart';
import 'package:ytm_lyrics_ios/features/update/presentation/widgets/update_check_host.dart';

const _latest39 = LatestVersion(
  version: '0.1.39',
  buildNumber: 39,
  commitTitle: 'feat: something',
);

Widget _harness({required LatestVersionFetcher fetcher}) {
  return ProviderScope(
    overrides: [
      packageInfoProvider.overrideWith(
        (ref) async => PackageInfo(
          appName: 'Kotone',
          packageName: 'io.github.hisame1119.ytm_lyrics',
          version: '0.1.38',
          buildNumber: '38',
          buildSignature: '',
        ),
      ),
      updateCheckerProvider.overrideWith(
        (ref) => UpdateChecker(dio: Dio(), fetcher: fetcher),
      ),
    ],
    child: Consumer(
      builder: (context, ref, _) {
        return MaterialApp(
          navigatorKey: ref.watch(rootNavigatorKeyProvider),
          home: const UpdateCheckHost(child: Scaffold(body: Text('home'))),
        );
      },
    ),
  );
}

void main() {
  setUp(() {
    UpdateCheckHost.resetCheckedForTest();
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('新しいビルドがあるとポップアップが出る', (tester) async {
    await tester.pumpWidget(_harness(fetcher: () async => _latest39));
    await tester.pumpAndSettle();
    expect(find.text('新しいベータ版があります'), findsOneWidget);
    expect(find.textContaining('0.1.39'), findsOneWidget);
    expect(find.text('あとで'), findsOneWidget);
    expect(find.text('ダウンロード'), findsOneWidget);
  });

  testWidgets('バリアタップで閉じてもビルド番号が記憶される', (tester) async {
    await tester.pumpWidget(_harness(fetcher: () async => _latest39));
    await tester.pumpAndSettle();
    expect(find.text('新しいベータ版があります'), findsOneWidget);

    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('新しいベータ版があります'), findsNothing);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(dismissedBuildKey), 39);
  });

  testWidgets('取得失敗ではポップアップが出ない', (tester) async {
    await tester.pumpWidget(
      _harness(fetcher: () async => throw Exception('offline')),
    );
    await tester.pumpAndSettle();
    expect(find.text('新しいベータ版があります'), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('最新版でなければポップアップが出ない', (tester) async {
    await tester.pumpWidget(
      _harness(
        fetcher: () async => const LatestVersion(
          version: '0.1.38',
          buildNumber: 38,
          commitTitle: '',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('新しいベータ版があります'), findsNothing);
  });
}
