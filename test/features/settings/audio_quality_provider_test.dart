import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ytm_lyrics_ios/features/settings/presentation/providers/audio_quality_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('defaults to high quality', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(audioQualityProvider), AudioQuality.high);
  });

  test('restores saved normal quality and persists changes', () async {
    SharedPreferences.setMockInitialValues({'audio_quality_v1': 'normal'});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(audioQualityProvider);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(audioQualityProvider), AudioQuality.normal);

    await container
        .read(audioQualityProvider.notifier)
        .setQuality(AudioQuality.high);
    expect(container.read(audioQualityProvider), AudioQuality.high);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('audio_quality_v1'), 'high');
  });

  test('user change is not overwritten by initial load', () async {
    SharedPreferences.setMockInitialValues({'audio_quality_v1': 'normal'});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(audioQualityProvider);
    // 初期読み込み完了前にユーザーが切り替える。
    await container
        .read(audioQualityProvider.notifier)
        .setQuality(AudioQuality.high);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(audioQualityProvider), AudioQuality.high);
  });
}
