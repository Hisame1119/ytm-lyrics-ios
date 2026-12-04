import 'dart:convert';
import 'dart:typed_data';

/// Ogg/Opus サニタイズおよび埋め込みメタデータ抽出の結果。
class OggOpusSanitizeResult {
  const OggOpusSanitizeResult({
    required this.audioBytes,
    required this.wasSanitized,
    this.coverArtBytes,
    this.coverArtMimeType,
    this.title,
    this.artist,
    this.album,
  });

  final Uint8List audioBytes;
  final bool wasSanitized;
  final Uint8List? coverArtBytes;
  final String? coverArtMimeType;
  final String? title;
  final String? artist;
  final String? album;
}

/// 巨大なマルチページ `OpusTags` を無劣化で正規化し、
/// 埋め込みカバーアート (`METADATA_BLOCK_PICTURE`) や基本タグを抽出する。
///
/// Dart VM / Dart2JS / Dart2Wasm の全ターゲットで同一動作するよう、
/// 64-bit 整数アクセスや 64-bit シフトは使用しない。
class OggOpusSanitizer {
  const OggOpusSanitizer._();

  static const int _headerSize = 27;
  static const int _crcOffset = 22;
  static const int _sequenceOffset = 18;
  static const int _serialOffset = 14;
  static const int _maxInlineTagsBytes = 1024;
  static const int _maxCommentCount = 1024;

  static const List<int> _oggMagic = [0x4F, 0x67, 0x67, 0x53]; // OggS
  static const List<int> _opusHeadMagic = [
    0x4F,
    0x70,
    0x75,
    0x73,
    0x48,
    0x65,
    0x61,
    0x64,
  ]; // OpusHead
  static const List<int> _opusTagsMagic = [
    0x4F,
    0x70,
    0x75,
    0x73,
    0x54,
    0x61,
    0x67,
    0x73,
  ]; // OpusTags

  static final Uint32List _crcTable = _buildCrcTable();

  static Uint32List _buildCrcTable() {
    final table = Uint32List(256);
    for (var i = 0; i < 256; i++) {
      var r = (i << 24) & 0xFFFFFFFF;
      for (var bit = 0; bit < 8; bit++) {
        if ((r & 0x80000000) != 0) {
          r = (((r << 1) & 0xFFFFFFFF) ^ 0x04C11DB7) & 0xFFFFFFFF;
        } else {
          r = (r << 1) & 0xFFFFFFFF;
        }
      }
      table[i] = r;
    }
    return table;
  }

  /// Ogg 仕様準拠（MSB-first, 多項式 `0x04C11DB7`, init 0, finalXor 0）で
  /// 指定ページの CRC-32 を算出する（bytes 22..25 は 0 として扱う）。
  static int computeOggCrc32(Uint8List data, int offset, int length) {
    var crc = 0;
    for (var i = 0; i < length; i++) {
      final byte = (i >= _crcOffset && i < _crcOffset + 4)
          ? 0
          : data[offset + i];
      final idx = ((crc >>> 24) ^ byte) & 0xFF;
      crc = (((crc << 8) & 0xFFFFFFFF) ^ _crcTable[idx]) & 0xFFFFFFFF;
    }
    return crc & 0xFFFFFFFF;
  }

  /// Ogg/Opus バイト列を解析し、必要に応じて `OpusTags` を最小ページへ再構築する。
  static OggOpusSanitizeResult sanitize(Uint8List input) {
    final page0 = _readPageAt(input, 0);
    if (page0 == null) {
      return OggOpusSanitizeResult(audioBytes: input, wasSanitized: false);
    }

    if (page0.payloadLength < _opusHeadMagic.length ||
        !_matchesBytes(input, page0.payloadStart, _opusHeadMagic)) {
      return OggOpusSanitizeResult(audioBytes: input, wasSanitized: false);
    }

    final page1 = _readPageAt(input, page0.nextOffset);
    if (page1 == null ||
        page1.payloadLength < _opusTagsMagic.length ||
        !_matchesBytes(input, page1.payloadStart, _opusTagsMagic)) {
      return OggOpusSanitizeResult(audioBytes: input, wasSanitized: false);
    }

    // OpusTags パケットを構成する連続ページを収集
    final tagsChunks = <Uint8List>[];
    var totalTagsPayloadLen = 0;
    if (page1.payloadLength > 0) {
      tagsChunks.add(
        Uint8List.sublistView(
          input,
          page1.payloadStart,
          page1.payloadStart + page1.payloadLength,
        ),
      );
      totalTagsPayloadLen += page1.payloadLength;
    }

    var tagsPageCount = 1;
    var scanOffset = page1.nextOffset;
    while (scanOffset < input.length) {
      final nextPage = _readPageAt(input, scanOffset);
      if (nextPage == null) {
        // Ogg ページ終端が不完全な場合は安全のため無改変で返却
        return OggOpusSanitizeResult(audioBytes: input, wasSanitized: false);
      }
      if ((nextPage.headerType & 0x01) == 0) {
        break;
      }
      tagsPageCount++;
      if (nextPage.payloadLength > 0) {
        tagsChunks.add(
          Uint8List.sublistView(
            input,
            nextPage.payloadStart,
            nextPage.payloadStart + nextPage.payloadLength,
          ),
        );
        totalTagsPayloadLen += nextPage.payloadLength;
      }
      scanOffset = nextPage.nextOffset;
    }

    final firstAudioOffset = scanOffset;
    final tagsTotalPageBytes = firstAudioOffset - page1.offset;
    final tagsPacket = _concatChunks(tagsChunks, totalTagsPayloadLen);
    final metadata = _parseVorbisComments(tagsPacket);

    final needsRewrite =
        tagsPageCount > 1 || tagsTotalPageBytes > _maxInlineTagsBytes;
    if (!needsRewrite) {
      return OggOpusSanitizeResult(
        audioBytes: input,
        wasSanitized: false,
        coverArtBytes: metadata.coverArtBytes,
        coverArtMimeType: metadata.coverArtMimeType,
        title: metadata.title,
        artist: metadata.artist,
        album: metadata.album,
      );
    }

    // 後続の音声ページがすべて正しい Ogg ページであることを検証する
    final audioPages = <_OggPageSlice>[];
    var audioScan = firstAudioOffset;
    while (audioScan < input.length) {
      final slice = _readPageAt(input, audioScan);
      if (slice == null) {
        // 破損ページが含まれる場合は音声本体は改変せず、メタデータだけ返す
        return OggOpusSanitizeResult(
          audioBytes: input,
          wasSanitized: false,
          coverArtBytes: metadata.coverArtBytes,
          coverArtMimeType: metadata.coverArtMimeType,
          title: metadata.title,
          artist: metadata.artist,
          album: metadata.album,
        );
      }
      audioPages.add(slice);
      audioScan = slice.nextOffset;
    }

    // 最小 16 バイトペイロード (44 バイトページ) の RFC 7845 準拠 OpusTags を構築
    final minimalTagsPage = _buildMinimalOpusTagsPage(
      serialBytesOffset: page0.offset + _serialOffset,
      sourceForSerial: input,
      sequenceNumber: 1,
    );

    final remainingAudioBytes = input.length - firstAudioOffset;
    final totalOutSize =
        page0.totalLength + minimalTagsPage.length + remainingAudioBytes;
    final out = Uint8List(totalOutSize);

    // Page 0 (OpusHead)
    out.setRange(0, page0.totalLength, input, page0.offset);
    _writeUint32LE(out, _sequenceOffset, 0);
    final page0Crc = computeOggCrc32(out, 0, page0.totalLength);
    _writeUint32LE(out, _crcOffset, page0Crc);

    var writeCursor = page0.totalLength;

    // Page 1 (最小 OpusTags)
    out.setRange(
      writeCursor,
      writeCursor + minimalTagsPage.length,
      minimalTagsPage,
    );
    writeCursor += minimalTagsPage.length;

    // Page 2..N (音声ページを無劣化コピーしつつ sequence と CRC を更新)
    var seq = 2;
    for (final audioPage in audioPages) {
      out.setRange(
        writeCursor,
        writeCursor + audioPage.totalLength,
        input,
        audioPage.offset,
      );
      _writeUint32LE(out, writeCursor + _sequenceOffset, seq);
      final crc = computeOggCrc32(out, writeCursor, audioPage.totalLength);
      _writeUint32LE(out, writeCursor + _crcOffset, crc);
      writeCursor += audioPage.totalLength;
      seq++;
    }

    return OggOpusSanitizeResult(
      audioBytes: out,
      wasSanitized: true,
      coverArtBytes: metadata.coverArtBytes,
      coverArtMimeType: metadata.coverArtMimeType,
      title: metadata.title,
      artist: metadata.artist,
      album: metadata.album,
    );
  }

  static Uint8List _buildMinimalOpusTagsPage({
    required Uint8List sourceForSerial,
    required int serialBytesOffset,
    required int sequenceNumber,
  }) {
    // Header (27) + SegmentTable (1: [16]) + Payload (16: OpusTags + 0 + 0) = 44 bytes
    final page = Uint8List(44);
    page.setRange(0, 4, _oggMagic);
    page[4] = 0; // version
    page[5] = 0x00; // header_type_flag
    // bytes 6..13: granule position = 0 (already 0)
    page.setRange(
      _serialOffset,
      _serialOffset + 4,
      sourceForSerial,
      serialBytesOffset,
    );
    _writeUint32LE(page, _sequenceOffset, sequenceNumber);
    page[26] = 1; // number_page_segments
    page[27] = 16; // segment lacing value
    page.setRange(28, 36, _opusTagsMagic);
    // bytes 36..39 (vendor_length = 0), 40..43 (comment_list_length = 0)

    final crc = computeOggCrc32(page, 0, page.length);
    _writeUint32LE(page, _crcOffset, crc);
    return page;
  }

  static _OggPageSlice? _readPageAt(Uint8List data, int offset) {
    if (offset < 0 || offset + _headerSize > data.length) {
      return null;
    }
    if (!_matchesBytes(data, offset, _oggMagic)) {
      return null;
    }
    final numSegs = data[offset + 26];
    final segTableEnd = offset + _headerSize + numSegs;
    if (segTableEnd > data.length) {
      return null;
    }
    var payloadLen = 0;
    for (var i = 0; i < numSegs; i++) {
      payloadLen += data[offset + _headerSize + i];
    }
    final nextOffset = segTableEnd + payloadLen;
    if (nextOffset > data.length) {
      return null;
    }
    return _OggPageSlice(
      offset: offset,
      headerType: data[offset + 5],
      payloadStart: segTableEnd,
      payloadLength: payloadLen,
      totalLength: nextOffset - offset,
      nextOffset: nextOffset,
    );
  }

  static bool _matchesBytes(Uint8List data, int offset, List<int> expected) {
    if (offset < 0 || offset + expected.length > data.length) {
      return false;
    }
    for (var i = 0; i < expected.length; i++) {
      if (data[offset + i] != expected[i]) {
        return false;
      }
    }
    return true;
  }

  static Uint8List _concatChunks(List<Uint8List> chunks, int totalLength) {
    if (chunks.isEmpty || totalLength <= 0) {
      return Uint8List(0);
    }
    if (chunks.length == 1) {
      return chunks.first;
    }
    final merged = Uint8List(totalLength);
    var cursor = 0;
    for (final chunk in chunks) {
      merged.setRange(cursor, cursor + chunk.length, chunk);
      cursor += chunk.length;
    }
    return merged;
  }

  static _ExtractedVorbisMetadata _parseVorbisComments(Uint8List packet) {
    if (packet.length < 16 || !_matchesBytes(packet, 0, _opusTagsMagic)) {
      return const _ExtractedVorbisMetadata();
    }

    var cursor = 8;
    final vendorLen = _readUint32LE(packet, cursor);
    cursor += 4;
    if (vendorLen < 0 || cursor + vendorLen + 4 > packet.length) {
      return const _ExtractedVorbisMetadata();
    }
    cursor += vendorLen;

    final commentCount = _readUint32LE(packet, cursor);
    cursor += 4;
    final safeCount = commentCount.clamp(0, _maxCommentCount);

    String? title;
    String? artist;
    String? album;
    Uint8List? frontCoverBytes;
    String? frontCoverMime;
    Uint8List? fallbackCoverBytes;
    String? fallbackCoverMime;

    for (var i = 0; i < safeCount; i++) {
      if (cursor + 4 > packet.length) {
        break;
      }
      final entryLen = _readUint32LE(packet, cursor);
      cursor += 4;
      if (entryLen <= 0 || cursor + entryLen > packet.length) {
        if (entryLen == 0) continue;
        break;
      }

      final entryBytes = Uint8List.sublistView(
        packet,
        cursor,
        cursor + entryLen,
      );
      cursor += entryLen;

      final eqIdx = entryBytes.indexOf(0x3D); // '='
      if (eqIdx <= 0) {
        continue;
      }

      final key = ascii
          .decode(entryBytes.sublist(0, eqIdx), allowInvalid: true)
          .trim()
          .toUpperCase();
      final valueBytes = Uint8List.sublistView(entryBytes, eqIdx + 1);

      if (key == 'METADATA_BLOCK_PICTURE') {
        final pic = _decodeFlacPicture(valueBytes);
        if (pic != null) {
          if (pic.pictureType == 3 && frontCoverBytes == null) {
            frontCoverBytes = pic.imageBytes;
            frontCoverMime = pic.mimeType;
          } else if (fallbackCoverBytes == null) {
            fallbackCoverBytes = pic.imageBytes;
            fallbackCoverMime = pic.mimeType;
          }
        }
        continue;
      }

      final value = utf8.decode(valueBytes, allowMalformed: true).trim();
      if (value.isEmpty) {
        continue;
      }

      switch (key) {
        case 'TITLE':
          title ??= value;
        case 'ARTIST':
          artist ??= value;
        case 'ALBUM':
          album ??= value;
      }
    }

    return _ExtractedVorbisMetadata(
      coverArtBytes: frontCoverBytes ?? fallbackCoverBytes,
      coverArtMimeType: frontCoverBytes != null
          ? frontCoverMime
          : fallbackCoverMime,
      title: title,
      artist: artist,
      album: album,
    );
  }

  static _DecodedFlacPicture? _decodeFlacPicture(Uint8List asciiBase64Bytes) {
    try {
      final rawB64 = ascii
          .decode(asciiBase64Bytes, allowInvalid: true)
          .replaceAll(RegExp(r'\s+'), '');
      if (rawB64.isEmpty) {
        return null;
      }
      final pic = base64Decode(rawB64);
      if (pic.length < 32) {
        return null;
      }

      var offset = 0;
      final pictureType = _readUint32BE(pic, offset);
      offset += 4;

      final mimeLen = _readUint32BE(pic, offset);
      offset += 4;
      if (mimeLen < 0 || offset + mimeLen + 4 > pic.length) {
        return null;
      }
      final mimeType = ascii
          .decode(
            Uint8List.sublistView(pic, offset, offset + mimeLen),
            allowInvalid: true,
          )
          .trim();
      offset += mimeLen;

      final descLen = _readUint32BE(pic, offset);
      offset += 4;
      if (descLen < 0 || offset + descLen + 20 > pic.length) {
        return null;
      }
      offset += descLen;

      // width(4), height(4), colorDepth(4), indexedColors(4)
      offset += 16;

      final imageLen = _readUint32BE(pic, offset);
      offset += 4;
      if (imageLen <= 0 || offset + imageLen > pic.length) {
        return null;
      }

      final imageBytes = Uint8List.fromList(
        Uint8List.sublistView(pic, offset, offset + imageLen),
      );
      return _DecodedFlacPicture(
        pictureType: pictureType,
        mimeType: mimeType.isNotEmpty
            ? mimeType
            : _inferMimeTypeFromMagic(imageBytes),
        imageBytes: imageBytes,
      );
    } catch (_) {
      return null;
    }
  }

  static String? _inferMimeTypeFromMagic(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'image/png';
    }
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }
    return null;
  }

  static int _readUint32LE(Uint8List data, int offset) {
    return (data[offset] |
            (data[offset + 1] << 8) |
            (data[offset + 2] << 16) |
            (data[offset + 3] << 24)) &
        0xFFFFFFFF;
  }

  static int _readUint32BE(Uint8List data, int offset) {
    return ((data[offset] << 24) |
            (data[offset + 1] << 16) |
            (data[offset + 2] << 8) |
            data[offset + 3]) &
        0xFFFFFFFF;
  }

  static void _writeUint32LE(Uint8List data, int offset, int value) {
    final v = value & 0xFFFFFFFF;
    data[offset] = v & 0xFF;
    data[offset + 1] = (v >>> 8) & 0xFF;
    data[offset + 2] = (v >>> 16) & 0xFF;
    data[offset + 3] = (v >>> 24) & 0xFF;
  }
}

class _OggPageSlice {
  const _OggPageSlice({
    required this.offset,
    required this.headerType,
    required this.payloadStart,
    required this.payloadLength,
    required this.totalLength,
    required this.nextOffset,
  });

  final int offset;
  final int headerType;
  final int payloadStart;
  final int payloadLength;
  final int totalLength;
  final int nextOffset;
}

class _ExtractedVorbisMetadata {
  const _ExtractedVorbisMetadata({
    this.coverArtBytes,
    this.coverArtMimeType,
    this.title,
    this.artist,
    this.album,
  });

  final Uint8List? coverArtBytes;
  final String? coverArtMimeType;
  final String? title;
  final String? artist;
  final String? album;
}

class _DecodedFlacPicture {
  const _DecodedFlacPicture({
    required this.pictureType,
    required this.mimeType,
    required this.imageBytes,
  });

  final int pictureType;
  final String? mimeType;
  final Uint8List imageBytes;
}
