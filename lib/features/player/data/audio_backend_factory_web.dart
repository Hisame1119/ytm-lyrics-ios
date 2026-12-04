import 'audio_backend.dart';
import 'web_audio_backend.dart';

AudioBackend createPlatformAudioBackend() => WebAudioBackend();
