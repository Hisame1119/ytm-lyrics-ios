import 'package:material_ui/material_ui.dart';

import 'artwork_image_provider_stub.dart'
    if (dart.library.io) 'artwork_image_provider_io.dart';

/// `file://` ローカルファイルと HTTP/Blob URL の双方に対応する [ImageProvider] を生成する。
ImageProvider buildArtworkImageProvider(String resolvedUrl) {
  return createPlatformArtworkImageProvider(resolvedUrl);
}
