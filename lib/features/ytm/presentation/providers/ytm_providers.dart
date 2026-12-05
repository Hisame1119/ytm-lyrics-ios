import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/dio_provider.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../data/ytm_innertube_client.dart';
import '../../domain/ytm_models.dart';

/// YouTube Music InnerTube API クライアントプロバイダ。
final ytmInnerTubeClientProvider = Provider<YtmApiClient>((ref) {
  final dio = ref.watch(dioProvider);
  return YtmInnerTubeClient(
    dio: dio,
    credentialsProvider: () => ref.read(authControllerProvider).credentials,
  );
});

/// Home フィード棚一覧プロバイダ。
final ytmHomeShelvesProvider = FutureProvider<List<YtmShelf>>((ref) async {
  final client = ref.watch(ytmInnerTubeClientProvider);
  return client.fetchHome();
});

/// Explore フィード棚一覧プロバイダ。
final ytmExploreShelvesProvider = FutureProvider<List<YtmShelf>>((ref) async {
  final client = ref.watch(ytmInnerTubeClientProvider);
  return client.fetchExplore();
});

/// サインイン中アカウントのライブラリ棚一覧プロバイダ。
final ytmAccountLibraryProvider = FutureProvider<List<YtmShelf>>((ref) async {
  final signedIn = ref.watch(
    authControllerProvider.select((s) => s.isSignedIn),
  );
  if (!signedIn) {
    return const [];
  }
  return ref.watch(ytmInnerTubeClientProvider).fetchLibrary();
});

/// サインイン中アカウントの高評価した曲一覧プロバイダ。
final ytmAccountLikedSongsProvider = FutureProvider<List<YtmTrack>>((
  ref,
) async {
  final signedIn = ref.watch(
    authControllerProvider.select((s) => s.isSignedIn),
  );
  if (!signedIn) {
    return const [];
  }
  return ref.watch(ytmInnerTubeClientProvider).fetchLikedSongs();
});
