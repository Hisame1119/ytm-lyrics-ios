import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/lyrics/presentation/providers/lyrics_providers.dart';
import 'app_layout.dart';

/// 横画面レイアウト設定に応じて画面の向きを固定するホスト。
///
/// `SystemChrome.setPreferredOrientations` を呼ぶきっかけは 3 つ:
/// 保存値の読み込み完了、設定の切り替え、ディスプレイ短辺が 600dp を
/// またいだとき（折りたたみの開閉）。読み込みが済むまでは何も呼ばない。
/// Web・デスクトップでは呼ばない。
class OrientationPolicyHost extends ConsumerStatefulWidget {
  const OrientationPolicyHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<OrientationPolicyHost> createState() =>
      _OrientationPolicyHostState();
}

class _OrientationPolicyHostState extends ConsumerState<OrientationPolicyHost>
    with WidgetsBindingObserver {
  ProviderSubscription<LyricsSettingsState>? _settingsSubscription;
  double? _lastDisplayShortSide;
  bool? _lastAppliedLandscape;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastDisplayShortSide = AppLayout.displayShortSide();
    _settingsSubscription = ref.listenManual<LyricsSettingsState>(
      lyricsSettingsProvider,
      (previous, next) {
        final justLoaded =
            !(previous?.prefsLoaded ?? false) && next.prefsLoaded;
        final toggled =
            previous != null &&
            previous.landscapeLayout != next.landscapeLayout;
        if (justLoaded || toggled) {
          _applyOrientation(next, force: true);
        }
      },
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _settingsSubscription?.close();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    final shortSide = AppLayout.displayShortSide();
    final previous = _lastDisplayShortSide;
    _lastDisplayShortSide = shortSide;
    if (previous == null || shortSide == null) return;
    final crossed =
        (previous < AppLayout.deviceDefaultThreshold) !=
        (shortSide < AppLayout.deviceDefaultThreshold);
    if (crossed) {
      _applyOrientation(ref.read(lyricsSettingsProvider), force: true);
    }
  }

  void _applyOrientation(LyricsSettingsState settings, {bool force = false}) {
    // 読み込み前は OS の設定どおり（全方向）のままにする
    if (!settings.prefsLoaded) return;
    // Web・デスクトップでは効かないため呼ばない
    final view = View.of(context);
    final windowSize = view.physicalSize / view.devicePixelRatio;
    if (!AppLayout.canLockOrientation(windowSize: windowSize)) return;
    final landscape = AppLayout.effectiveLandscape(settings);
    if (!force && landscape == _lastAppliedLandscape) return;
    _lastAppliedLandscape = landscape;
    unawaited(
      SystemChrome.setPreferredOrientations(
        landscape
            ? DeviceOrientation.values
            : const [DeviceOrientation.portraitUp],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
