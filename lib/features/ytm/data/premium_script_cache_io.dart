import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'premium_script_cache.dart';

/// アプリサポートディレクトリ配下のファイルキャッシュ。
class _FilePremiumScriptCache implements PremiumScriptCache {
  Future<Directory>? _dirFuture;

  Future<Directory> _ensureDir() {
    return _dirFuture ??= () async {
      final support = await getApplicationSupportDirectory();
      final dir = Directory(
        '${support.path}${Platform.pathSeparator}premium_audio_cache',
      );
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    }();
  }

  Future<File> _file(String name) async {
    final dir = await _ensureDir();
    final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    return File('${dir.path}${Platform.pathSeparator}$safe');
  }

  @override
  Future<String?> read(String name) async {
    try {
      final file = await _file(name);
      if (!await file.exists()) return null;
      final contents = await file.readAsString();
      return contents.isEmpty ? null : contents;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String name, String contents) async {
    try {
      final file = await _file(name);
      // 書き込み途中の破損を避けるため一時ファイル経由で置き換える。
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(contents, flush: true);
      await tmp.rename(file.path);
    } catch (_) {}
  }

  @override
  Future<List<String>> listNames() async {
    try {
      final dir = await _ensureDir();
      final names = <String>[];
      await for (final entity in dir.list()) {
        if (entity is File) {
          final name = entity.path.split(Platform.pathSeparator).last;
          if (!name.endsWith('.tmp')) names.add(name);
        }
      }
      return names;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> delete(String name) async {
    try {
      final file = await _file(name);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}

PremiumScriptCache createPremiumScriptCache() {
  return _FilePremiumScriptCache();
}
