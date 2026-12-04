import 'audio_backend.dart';
import 'mock_audio_backend.dart';

AudioBackend createPlatformAudioBackend() => MockAudioBackend();
