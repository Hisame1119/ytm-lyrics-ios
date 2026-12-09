import 'package:material_ui/material_ui.dart';

ImageProvider createPlatformArtworkImageProvider(String resolvedUrl) {
  return NetworkImage(resolvedUrl);
}
