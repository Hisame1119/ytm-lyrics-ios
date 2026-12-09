import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/offline_media_store.dart';
import '../../domain/download_models.dart';
import '../controllers/download_controller.dart';

final offlineMediaStoreProvider = Provider<OfflineMediaStore>((ref) {
  final store = createOfflineMediaStore();
  ref.onDispose(() {
    store.dispose();
  });
  return store;
});

final downloadBytesFetcherProvider = Provider<DownloadBytesFetcher>((ref) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(minutes: 5),
      followRedirects: true,
    ),
  );
  ref.onDispose(dio.close);

  return (
    String url, {
    Map<String, String> headers = const {},
    CancelToken? cancelToken,
    void Function(int received, int total)? onReceiveProgress,
  }) async {
    final resp = await dio.get<List<int>>(
      url,
      options: Options(
        headers: headers.isEmpty ? null : headers,
        responseType: ResponseType.bytes,
      ),
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
    );
    final data = resp.data;
    final bytes = data is Uint8List
        ? data
        : Uint8List.fromList(data ?? const <int>[]);
    final contentType = resp.headers.value(Headers.contentTypeHeader);
    return (bytes: bytes, contentType: contentType);
  };
});

final downloadControllerProvider =
    NotifierProvider<DownloadController, DownloadsState>(
      DownloadController.new,
    );
