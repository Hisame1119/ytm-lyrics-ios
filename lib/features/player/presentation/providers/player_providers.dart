import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/audio_backend.dart';
import '../../domain/player_models.dart';
import '../controllers/player_controller.dart';

/// プラットフォームに適した [AudioBackend] プロバイダ。
final audioBackendProvider = Provider<AudioBackend>((ref) {
  final backend = createAudioBackend();
  ref.onDispose(() {
    unawaited(backend.dispose());
  });
  return backend;
});

/// 60fps/120fps の歌詞同期描画向けに再生位置（ms）を配信する [ValueNotifier]。
final playerPositionNotifierProvider = Provider<ValueNotifier<int>>((ref) {
  final notifier = ValueNotifier<int>(0);
  ref.onDispose(notifier.dispose);
  return notifier;
});

/// プレイヤー全体の再生キュー・状態管理プロバイダ。
final playerControllerProvider =
    NotifierProvider<PlayerController, PlayerQueueState>(PlayerController.new);
