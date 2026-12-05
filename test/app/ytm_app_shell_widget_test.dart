import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ytm_lyrics_ios/app/app.dart';
import 'package:ytm_lyrics_ios/features/auth/data/auth_credential_store.dart';
import 'package:ytm_lyrics_ios/features/auth/data/web_server_auth_client.dart';
import 'package:ytm_lyrics_ios/features/auth/domain/auth_models.dart';
import 'package:ytm_lyrics_ios/features/auth/presentation/providers/auth_providers.dart';
import 'package:ytm_lyrics_ios/features/lyrics/data/providers/lyrics_repository.dart';
import 'package:ytm_lyrics_ios/features/lyrics/domain/lyrics_models.dart';
import 'package:ytm_lyrics_ios/features/lyrics/domain/lyrics_provider.dart';
import 'package:ytm_lyrics_ios/features/lyrics/presentation/providers/lyrics_providers.dart';
import 'package:ytm_lyrics_ios/features/lyrics/presentation/widgets/lyrics_view.dart';
import 'package:ytm_lyrics_ios/features/player/data/mock_audio_backend.dart';
import 'package:ytm_lyrics_ios/features/player/presentation/providers/player_providers.dart';
import 'package:ytm_lyrics_ios/features/player/presentation/screens/full_screen_player_screen.dart';
import 'package:ytm_lyrics_ios/features/player/presentation/widgets/mini_player.dart';
import 'package:ytm_lyrics_ios/features/translation/data/lyrics_translation_service.dart';
import 'package:ytm_lyrics_ios/features/translation/domain/translation_models.dart';
import 'package:ytm_lyrics_ios/features/ytm/data/ytm_innertube_client.dart';
import 'package:ytm_lyrics_ios/features/ytm/domain/ytm_models.dart';
import 'package:ytm_lyrics_ios/features/ytm/presentation/providers/ytm_providers.dart';
import 'package:ytm_lyrics_ios/features/ytm/presentation/screens/library_screen.dart';

class _WidgetTestYtmClient implements YtmApiClient {
  static const _song1 = YtmTrack(
    videoId: 'wt_song_1',
    title: 'Midnight Velocity',
    artist: 'TestWave',
    album: 'SynthEP',
    durationSeconds: 190,
  );
  static const _song2 = YtmTrack(
    videoId: 'wt_song_2',
    title: 'Dawn Horizon',
    artist: 'Daylight Unit',
    album: 'MorningLP',
    durationSeconds: 210,
  );

  @override
  Future<List<YtmShelf>> fetchHome({CancelToken? cancelToken}) async {
    return const [
      YtmShelf(title: 'クイックピック', items: [_song1, _song2]),
    ];
  }

  @override
  Future<List<YtmShelf>> fetchExplore({CancelToken? cancelToken}) async {
    return const [
      YtmShelf(title: 'トップチャート', items: [_song2]),
    ];
  }

  @override
  Future<List<YtmTrack>> search(
    String query, {
    YtmSearchFilter filter = YtmSearchFilter.songs,
    CancelToken? cancelToken,
  }) async {
    return const [_song1, _song2];
  }

  @override
  Future<YtmWatchNextResult> fetchWatchNext(
    String videoId, {
    String? playlistId,
    CancelToken? cancelToken,
  }) async {
    return const YtmWatchNextResult(
      queue: [_song1, _song2],
      lyricsBrowseId: 'MPLYt_wt',
      relatedBrowseId: 'MPTRt_wt',
    );
  }

  @override
  Future<List<YtmShelf>> fetchRelated(
    String browseId, {
    CancelToken? cancelToken,
  }) async {
    return const [
      YtmShelf(title: '関連ピックアップ', items: [_song2]),
    ];
  }

  @override
  Future<List<YtmTrack>> fetchBrowseTracks(
    String browseId, {
    String? params,
    CancelToken? cancelToken,
  }) async => const [_song1, _song2];

  @override
  Future<YtmOfficialLyricsData?> fetchOfficialLyrics(
    String videoId, {
    CancelToken? cancelToken,
  }) async => null;

  @override
  Future<YtmAccountInfo?> fetchAccountInfo({
    YtmAuthCredentials? overrideCredentials,
    CancelToken? cancelToken,
  }) async =>
      const YtmAccountInfo(name: 'Test Listener', handle: '@testlistener');

  @override
  Future<List<YtmShelf>> fetchLibrary({CancelToken? cancelToken}) async {
    return const [
      YtmShelf(title: '保存済みプレイリスト', items: [_song1]),
    ];
  }

  @override
  Future<List<YtmTrack>> fetchLikedSongs({CancelToken? cancelToken}) async {
    return const [_song2];
  }

  @override
  Future<void> setTrackLikeStatus(
    String videoId, {
    required bool liked,
    CancelToken? cancelToken,
  }) async {}

  @override
  Future<YtmStreamInfo?> resolveAudioStream(
    String videoId, {
    CancelToken? cancelToken,
  }) async {
    return YtmStreamInfo(
      videoId: videoId,
      url: 'https://rr1.googlevideo.com/videoplayback?v=$videoId',
      mimeType: 'audio/mp4',
      bitrate: 129000,
      durationSeconds: 190,
      expiresAt: DateTime.now().add(const Duration(hours: 6)),
    );
  }
}

class _WidgetTestLyricsProvider implements LyricsProvider {
  @override
  LyricsProviderType get type => LyricsProviderType.unison;

  @override
  String get displayName => 'Unison';

  @override
  Future<LyricsDocument?> fetchLyrics(
    LyricsQuery query, {
    CancelToken? cancelToken,
  }) async {
    return LyricsDocument(
      videoId: query.videoId,
      title: query.title,
      artist: query.artist,
      syncLevel: LyricsSyncLevel.syllable,
      lines: const [
        LyricsLine(
          index: 0,
          startMs: 0,
          endMs: 5000,
          spans: [
            LyricsSpan(
              text: 'Racing through neon nights',
              startMs: 0,
              endMs: 5000,
            ),
          ],
          text: 'Racing through neon nights',
          translation: 'ネオンの夜を駆け抜ける',
        ),
      ],
      source: LyricsProviderType.unison,
      attribution: const LyricsAttribution(
        providerName: 'Unison',
        providerUrl: 'https://unison.betterlyrics.org',
        submitterDisplayName: 'TestCurator',
      ),
    );
  }
}

class _NoOpWidgetTranslationService extends LyricsTranslationService {
  _NoOpWidgetTranslationService() : super(dio: Dio());

  @override
  Future<LyricsDocument> enhanceDocument(
    LyricsDocument doc, {
    required TranslationTargetLanguage targetLanguage,
    bool generateTranslation = true,
    bool generateTransliteration = true,
    CancelToken? cancelToken,
  }) async {
    return doc;
  }
}

class _MemoryAuthCredentialStore implements AuthCredentialStore {
  _MemoryAuthCredentialStore([this._creds]);

  YtmAuthCredentials? _creds;

  @override
  Future<YtmAuthCredentials?> load() async => _creds;

  @override
  Future<void> save(YtmAuthCredentials credentials) async {
    _creds = credentials;
  }

  @override
  Future<void> clear() async {
    _creds = null;
  }
}

class _FakeWebServerAuthClient extends WebServerAuthClient {
  _FakeWebServerAuthClient() : super(dio: Dio(), isWeb: false);

  WebServerAuthStatus _status = const WebServerAuthStatus(
    available: true,
    signedIn: false,
  );
  int _pollsWhileRunning = 0;

  @override
  bool get isEnabled => true;

  @override
  Future<WebServerAuthStatus> fetchSession({CancelToken? cancelToken}) async {
    if (_status.pcLoginRunning) {
      _pollsWhileRunning++;
      if (_pollsWhileRunning >= 1) {
        _status = const WebServerAuthStatus(
          available: true,
          signedIn: true,
          accountName: 'PC Linked User',
          accountHandle: '@pclinked',
          pcLoginRunning: false,
          pcLoginStatus: 'completed',
          pcLoginMessage: 'YouTube Music と連携しました',
        );
      }
    }
    return _status;
  }

  @override
  Future<WebServerAuthStatus> startPcBrowserLogin({
    CancelToken? cancelToken,
  }) async {
    _pollsWhileRunning = 0;
    _status = const WebServerAuthStatus(
      available: true,
      signedIn: false,
      pcLoginRunning: true,
      pcLoginStatus: 'running',
      pcLoginMessage: 'PC 上に Google ログインウィンドウを開きました',
    );
    return _status;
  }

  @override
  Future<void> clearServerSession({CancelToken? cancelToken}) async {
    _status = const WebServerAuthStatus(available: true, signedIn: false);
  }
}

Widget _buildTestApp(
  MockAudioBackend backend, {
  AuthCredentialStore? authStore,
  WebServerAuthClient? webAuthClient,
}) {
  return ProviderScope(
    overrides: [
      ytmInnerTubeClientProvider.overrideWithValue(_WidgetTestYtmClient()),
      audioBackendProvider.overrideWithValue(backend),
      lyricsRepositoryProvider.overrideWithValue(
        LyricsRepository(providers: [_WidgetTestLyricsProvider()]),
      ),
      lyricsTranslationServiceProvider.overrideWithValue(
        _NoOpWidgetTranslationService(),
      ),
      authCredentialStoreProvider.overrideWithValue(
        authStore ?? _MemoryAuthCredentialStore(),
      ),
      if (webAuthClient != null)
        webServerAuthClientProvider.overrideWithValue(webAuthClient),
    ],
    child: const YtmLyricsApp(),
  );
}

Future<void> _pumpFrames(WidgetTester tester, {int count = 6}) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _exerciseFullNavigationFlow(WidgetTester tester) async {
  final backend = MockAudioBackend();
  await tester.pumpWidget(_buildTestApp(backend));
  await _pumpFrames(tester);

  // Home 表示確認
  expect(find.text('YTM Music'), findsOneWidget);
  expect(find.text('クイックピック'), findsOneWidget);
  expect(find.text('Midnight Velocity'), findsOneWidget);

  // Explore タブへ切り替え
  await tester.tap(find.text('探索'));
  await _pumpFrames(tester);
  expect(find.text('トップチャート'), findsOneWidget);

  // Library タブへ切り替え
  await tester.tap(find.text('ライブラリ'));
  await _pumpFrames(tester);
  expect(find.text('いいねした曲'), findsOneWidget);

  // Search 画面を開き検索・再生
  await tester.tap(find.byTooltip('検索').last);
  await _pumpFrames(tester);
  await tester.enterText(find.byType(TextField), 'velocity');
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await _pumpFrames(tester);

  expect(find.text('Midnight Velocity'), findsWidgets);
  await tester.tap(find.text('Midnight Velocity').first);
  await _pumpFrames(tester);

  // MiniPlayer 出現確認 & タップで FullScreenPlayerScreen 展開
  expect(find.byType(MiniPlayer), findsOneWidget);
  await tester.tap(find.byType(MiniPlayer));
  await _pumpFrames(tester, count: 8);

  expect(find.byType(FullScreenPlayerScreen), findsOneWidget);
  expect(find.byType(LyricsView), findsOneWidget);
  expect(find.text('Unison・単語・音節同期'), findsOneWidget);
  final lyricsWidget = tester.widget<LyricsView>(find.byType(LyricsView));
  expect(lyricsWidget.document.lines.first.text, 'Racing through neon nights');
  expect(find.text('TestCurator'), findsOneWidget);

  // 3 タブ切替（「次の曲」→「関連」→「歌詞」）
  await tester.tap(find.text('次の曲'));
  await _pumpFrames(tester);
  expect(find.text('Dawn Horizon'), findsWidgets);

  await tester.tap(find.text('関連'));
  await _pumpFrames(tester);
  expect(find.text('関連ピックアップ'), findsOneWidget);

  await tester.tap(find.text('歌詞'));
  await _pumpFrames(tester);
  expect(find.byType(LyricsView), findsOneWidget);

  expect(tester.takeException(), isNull);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'navigates Home/Explore/Library/Search/MiniPlayer/Player at desktop 800x600',
    (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await _exerciseFullNavigationFlow(tester);
    },
  );

  testWidgets('navigates full flow at mobile 390x844 without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await _exerciseFullNavigationFlow(tester);
  });

  testWidgets('opens LyricsPlaygroundScreen from Library utility card', (
    tester,
  ) async {
    final backend = MockAudioBackend();
    await tester.pumpWidget(_buildTestApp(backend));
    await _pumpFrames(tester);

    await tester.tap(find.text('ライブラリ'));
    await _pumpFrames(tester);

    await tester.tap(find.text('歌詞プレイグラウンド'));
    await _pumpFrames(tester, count: 8);

    expect(find.text('Midnight Neon Horizon'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'opens SettingsScreen, toggles frame timing overlay, switches target language, and clears cache',
    (tester) async {
      final backend = MockAudioBackend();
      await tester.pumpWidget(_buildTestApp(backend));
      await _pumpFrames(tester);

      await tester.tap(find.byTooltip('設定・アカウント').last);
      await _pumpFrames(tester, count: 8);

      expect(find.text('設定・アカウント'), findsOneWidget);
      expect(find.byKey(const Key('frame_timing_overlay_pill')), findsNothing);

      final englishChip = find.widgetWithText(ChoiceChip, 'English');
      await tester.ensureVisible(englishChip);
      await tester.tap(englishChip);
      await _pumpFrames(tester);

      final profilerTile = find.text('フレームタイミング計測（FPS / UI / GPU）');
      await tester.drag(find.byType(ListView), const Offset(0, -350));
      await _pumpFrames(tester);
      await tester.ensureVisible(profilerTile);
      await _pumpFrames(tester);
      await tester.tap(profilerTile);
      await _pumpFrames(tester);
      expect(
        find.byKey(const Key('frame_timing_overlay_pill')),
        findsOneWidget,
      );

      await tester.tap(profilerTile);
      await _pumpFrames(tester);
      expect(find.byKey(const Key('frame_timing_overlay_pill')), findsNothing);

      final clearBtn = find.widgetWithText(OutlinedButton, '消去');
      await tester.ensureVisible(clearBtn);
      await _pumpFrames(tester);
      await tester.tap(clearBtn);
      await _pumpFrames(tester);
      expect(find.text('歌詞・翻訳キャッシュを消去しました'), findsOneWidget);

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('LibraryScreen shows signed-in account shelves and liked songs', (
    tester,
  ) async {
    final backend = MockAudioBackend();
    final signedInStore = _MemoryAuthCredentialStore(
      YtmAuthCredentials(
        rawCookie: 'SAPISID=test_sid; SID=abc',
        sapisid: 'test_sid',
        accountName: 'Test Listener',
        accountHandle: '@testlistener',
        savedAt: DateTime.utc(2026, 1, 1),
      ),
    );
    await tester.pumpWidget(_buildTestApp(backend, authStore: signedInStore));
    await _pumpFrames(tester);

    await tester.tap(find.text('ライブラリ'));
    await _pumpFrames(tester, count: 8);

    expect(find.text('Test Listener'), findsOneWidget);
    expect(find.text('@testlistener'), findsOneWidget);
    expect(find.text('保存済みプレイリスト'), findsOneWidget);
    expect(find.text('YouTube Music の高評価した曲'), findsOneWidget);
    expect(find.text('Dawn Horizon'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('いいねした曲'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(LibraryScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await _pumpFrames(tester);
    expect(find.text('いいねした曲'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  Future<void> verifyOffsetSheetViewport(
    WidgetTester tester,
    Size viewport,
  ) async {
    tester.view.physicalSize = viewport;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final backend = MockAudioBackend();
    await tester.pumpWidget(_buildTestApp(backend));
    await _pumpFrames(tester);

    await tester.tap(find.text('Midnight Velocity').first);
    await _pumpFrames(tester);
    await tester.tap(find.byType(MiniPlayer));
    await _pumpFrames(tester, count: 8);

    await tester.tap(find.byTooltip('歌詞設定'));
    await _pumpFrames(tester, count: 6);

    expect(find.text('歌詞同期・表示設定'), findsOneWidget);
    expect(find.text('-50ms'), findsOneWidget);
    expect(find.text('+10ms'), findsOneWidget);
    expect(find.byKey(const Key('lyrics_offset_slider')), findsOneWidget);
    expect(find.text('再取得'), findsOneWidget);

    await tester.tap(find.text('+10ms'));
    await _pumpFrames(tester);
    expect(find.text('+10 ms'), findsOneWidget);

    final englishChip = find.widgetWithText(ChoiceChip, 'English');
    await tester.ensureVisible(englishChip);
    await tester.tap(englishChip);
    await _pumpFrames(tester);

    expect(tester.takeException(), isNull);
  }

  testWidgets('enhanced offset sheet renders without overflow at 800x600', (
    tester,
  ) async {
    await verifyOffsetSheetViewport(tester, const Size(800, 600));
  });

  testWidgets('enhanced offset sheet renders without overflow at 390x844', (
    tester,
  ) async {
    await verifyOffsetSheetViewport(tester, const Size(390, 844));
  });

  testWidgets(
    'starts PC browser login from /auth/login, polls completion, and updates Settings',
    (tester) async {
      final backend = MockAudioBackend();
      final fakeWebAuth = _FakeWebServerAuthClient();
      await tester.pumpWidget(
        _buildTestApp(backend, webAuthClient: fakeWebAuth),
      );
      await _pumpFrames(tester);

      await tester.tap(find.byTooltip('設定・アカウント').last);
      await _pumpFrames(tester, count: 8);

      await tester.tap(find.text('Google でログイン'));
      await _pumpFrames(tester, count: 8);

      expect(find.text('PC ブラウザで Google ログイン（かんたん連携）'), findsOneWidget);
      await tester.tap(find.text('PC で Google ログイン画面を開く'));
      await _pumpFrames(tester);

      expect(find.text('ログイン完了を待機中...'), findsOneWidget);

      // ポーリングタイマー（2秒間隔）を進めて完了レスポンスを受け取る
      await tester.pump(const Duration(seconds: 2));
      await _pumpFrames(tester, count: 8);

      expect(find.text('PC Linked User'), findsOneWidget);
      expect(find.text('PC サーバ連携中'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
