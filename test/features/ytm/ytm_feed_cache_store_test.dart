import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ytm_lyrics_ios/features/auth/domain/auth_models.dart';
import 'package:ytm_lyrics_ios/features/ytm/data/ytm_feed_cache_store.dart';
import 'package:ytm_lyrics_ios/features/ytm/data/ytm_quick_access_store.dart';
import 'package:ytm_lyrics_ios/features/ytm/domain/ytm_models.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('YtmShelf round-trips cleanly through JSON serialization', () {
    const shelf = YtmShelf(
      title: 'クイックピック',
      browseId: 'FEmusic_moods_and_genres_category',
      browseParams: 'params_abc',
      items: [
        YtmTrack(
          videoId: 'vid_1',
          title: 'Track One',
          artist: 'Artist One',
          album: 'Album One',
          durationSeconds: 195,
          artworkUrl: 'https://example.com/art1.jpg',
        ),
        YtmTrack(
          videoId: '',
          title: 'Playlist One',
          artist: 'Curator',
          browseId: 'VLPL_123',
        ),
      ],
    );

    final restored = YtmShelf.fromJson(shelf.toJson());
    expect(restored, equals(shelf));
  });

  test(
    'YtmFeedCacheStore isolates scopes and clears target scope cleanly',
    () async {
      final store = YtmFeedCacheStore();
      const guestShelf = YtmShelf(
        title: 'ゲスト用',
        items: [YtmTrack(videoId: 'g1', title: 'Guest Song', artist: 'Guest')],
      );
      const userShelf = YtmShelf(
        title: 'パーソナライズ',
        items: [YtmTrack(videoId: 'u1', title: 'User Song', artist: 'User')],
      );
      const userTrack = YtmTrack(
        videoId: 'u2',
        title: 'Liked Song',
        artist: 'Fav Artist',
      );

      await store.saveShelves('guest', 'home', const [guestShelf]);
      await store.saveShelves('cookie_abc', 'home', const [userShelf]);
      await store.saveTracks('cookie_abc', 'liked', const [userTrack]);

      expect(await store.loadShelves('guest', 'home'), [guestShelf]);
      expect(await store.loadShelves('cookie_abc', 'home'), [userShelf]);
      expect(await store.loadTracks('cookie_abc', 'liked'), [userTrack]);

      await store.clearScope('cookie_abc');
      expect(await store.loadShelves('cookie_abc', 'home'), isNull);
      expect(await store.loadTracks('cookie_abc', 'liked'), isNull);
      expect(await store.loadShelves('guest', 'home'), [guestShelf]);
    },
  );

  test(
    'YtmAuthState.feedCacheScope is deterministic and ignores profile updates',
    () {
      const guestState = YtmAuthState();
      expect(guestState.feedCacheScope, 'guest');

      final serverState = YtmAuthState(
        credentials: YtmAuthCredentials(
          rawCookie: '',
          sapisid: '',
          savedAt: DateTime.utc(2026, 12, 9),
          isServerManaged: true,
        ),
      );
      expect(serverState.feedCacheScope, 'server');

      final initialCreds = YtmAuthCredentials(
        rawCookie: 'SAPISID=my_secret_sid; SID=123',
        sapisid: 'my_secret_sid',
        savedAt: DateTime.utc(2026, 12, 9),
      );
      final withProfile = initialCreds.copyWith(
        accountName: 'Test Listener',
        accountHandle: '@testlistener',
        avatarUrl: 'https://example.com/avatar.png',
      );
      final scope1 = YtmAuthState(credentials: initialCreds).feedCacheScope;
      final scope2 = YtmAuthState(credentials: withProfile).feedCacheScope;

      expect(scope1, startsWith('cookie_'));
      expect(scope1, isNot(contains('my_secret_sid')));
      expect(scope2, scope1);
    },
  );

  test('YtmQuickAccessStore persists pins per scope with max 9 cap and mergeQuickAccessTracks deduplicates', () async {
    final store = YtmQuickAccessStore();
    final elevenTracks = [
      for (var i = 0; i < 11; i++)
        YtmTrack(videoId: 'pin_$i', title: 'Pinned $i', artist: 'Artist $i'),
    ];

    await store.savePins('user_a', elevenTracks);
    final loadedA = await store.loadPins('user_a');
    expect(loadedA, hasLength(9));
    expect(loadedA.first.videoId, 'pin_0');
    expect(loadedA.last.videoId, 'pin_8');
    expect(await store.loadPins('guest'), isEmpty);

    final merged = mergeQuickAccessTracks(
      pinned: [loadedA[0], loadedA[1]],
      fallbackItems: [
        loadedA[1],
        const YtmTrack(videoId: 'fb_1', title: 'Fallback 1', artist: 'FB'),
        const YtmTrack(videoId: 'fb_2', title: 'Fallback 2', artist: 'FB'),
      ],
      maxItems: 9,
    );
    expect(merged.map((t) => t.videoId).toList(), [
      'pin_0',
      'pin_1',
      'fb_1',
      'fb_2',
    ]);

    await store.clearScope('user_a');
    expect(await store.loadPins('user_a'), isEmpty);
  });
}
