import 'dart:io';

import 'package:material_ui/material_ui.dart';

ImageProvider createPlatformArtworkImageProvider(String resolvedUrl) {
  final uri = Uri.tryParse(resolvedUrl);
  if (uri != null && uri.scheme == 'file') {
    return FileImage(File.fromUri(uri));
  }
  return NetworkImage(resolvedUrl);
}
