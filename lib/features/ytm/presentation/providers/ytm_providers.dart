import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/dio_provider.dart';
import '../../data/ytm_innertube_client.dart';
import '../../domain/ytm_models.dart';

/// YouTube Music InnerTube API クライアントプロバイダ。
final ytmInnerTubeClientProvider = Provider<YtmApiClient>((ref) {
  final dio = ref.watch(dioProvider);
  return YtmInnerTubeClient(dio: dio);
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
