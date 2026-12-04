import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'local_demo_loader.dart';

Future<LoadedLocalDemo?> loadBundledLocalDemo() async {
  try {
    final manifestResp = await web.window
        .fetch('local_demo/manifest.json'.toJS)
        .toDart;
    if (!manifestResp.ok) {
      return null;
    }

    final manifestText = (await manifestResp.text().toDart).toDart;
    final decoded = jsonDecode(manifestText);
    if (decoded is! Map<String, dynamic>) {
      return null;
    }

    final manifest = LocalDemoManifest.fromJson(decoded);
    final lyricsResp = await web.window.fetch(manifest.lyricsPath.toJS).toDart;
    if (!lyricsResp.ok) {
      return null;
    }

    final rawLyrics = (await lyricsResp.text().toDart).toDart;
    if (rawLyrics.trim().isEmpty) {
      return null;
    }

    return LoadedLocalDemo(manifest: manifest, rawLyrics: rawLyrics);
  } catch (_) {
    return null;
  }
}

Future<PickedLocalFile?> pickLocalAudioFile() async {
  final file = await _pickFile('audio/*,.opus,.m4a,.mp3,.wav,.aac,.flac,.ogg');
  if (file == null) {
    return null;
  }
  final url = web.URL.createObjectURL(file);
  return PickedLocalFile(fileName: file.name, objectUrl: url);
}

Future<PickedLocalFile?> pickLocalLyricsFile() async {
  final file = await _pickFile('.ttml,.xml,.lrc,.txt');
  if (file == null) {
    return null;
  }
  final text = (await file.text().toDart).toDart;
  return PickedLocalFile(fileName: file.name, textContent: text);
}

void revokeObjectUrl(String url) {
  if (url.startsWith('blob:')) {
    web.URL.revokeObjectURL(url);
  }
}

Future<web.File?> _pickFile(String accept) async {
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = accept
    ..style.display = 'none';

  final body = web.document.body;
  body?.appendChild(input);

  final completer = Completer<web.File?>();

  late final JSFunction onChangeJs;
  late final JSFunction onCancelJs;

  void cleanup() {
    input.removeEventListener('change', onChangeJs);
    input.removeEventListener('cancel', onCancelJs);
    input.remove();
  }

  onChangeJs = ((web.Event _) {
    final files = input.files;
    final picked = (files != null && files.length > 0) ? files.item(0) : null;
    cleanup();
    if (!completer.isCompleted) {
      completer.complete(picked);
    }
  }).toJS;

  onCancelJs = ((web.Event _) {
    cleanup();
    if (!completer.isCompleted) {
      completer.complete(null);
    }
  }).toJS;

  input.addEventListener('change', onChangeJs);
  input.addEventListener('cancel', onCancelJs);
  input.click();

  return completer.future;
}
