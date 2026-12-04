import 'dart:io';

import 'audio_backend.dart';
import 'mock_audio_backend.dart';
import 'native_audio_backend.dart';

AudioBackend createPlatformAudioBackend() {
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return MockAudioBackend();
  }
  if (Platform.isIOS || Platform.isAndroid || Platform.isMacOS) {
    return NativeAudioBackend();
  }
  return MockAudioBackend();
}
