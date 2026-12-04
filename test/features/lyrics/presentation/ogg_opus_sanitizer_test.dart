import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ytm_lyrics_ios/features/lyrics/presentation/audio/ogg_opus_sanitizer.dart';

void main() {
  group('OggOpusSanitizer', () {
    test('computeOggCrc32 ignores CRC field bytes and detects bit flips', () {
      final headPayload = Uint8List.fromList([
        ...ascii.encode('OpusHead'),
        1,
        2,
        0x38,
        0x01,
        0x80,
        0xBB,
        0x00,
        0x00,
        0,
        0,
        0,
      ]);
      final page = _buildOggPage(
        headerType: 0x02,
        granuleLow: 0,
        serial: 0x79746D72,
        sequence: 0,
        payload: headPayload,
      );

      final crc = OggOpusSanitizer.computeOggCrc32(page, 0, page.length);
      expect(_readUint32LE(page, 22), crc);

      // ページ格納 CRC バイト自体が異なっていても算出値は同一になること
      final mutatedCrcField = Uint8List.fromList(page);
      mutatedCrcField[22] ^= 0xFF;
      expect(
        OggOpusSanitizer.computeOggCrc32(
          mutatedCrcField,
          0,
          mutatedCrcField.length,
        ),
        crc,
      );

      // ペイロード内の 1 ビット変化は検出されること
      final flippedPayload = Uint8List.fromList(page);
      flippedPayload[flippedPayload.length - 1] ^= 0x01;
      expect(
        OggOpusSanitizer.computeOggCrc32(
          flippedPayload,
          0,
          flippedPayload.length,
        ),
        isNot(crc),
      );
    });

    test('strips multi-page OpusTags with trailing zero-length continuation page and extracts JPEG cover art', () {
      final headPayload = Uint8List.fromList([
        ...ascii.encode('OpusHead'),
        1,
        2,
        0x38,
        0x01,
        0x80,
        0xBB,
        0x00,
        0x00,
        0,
        0,
        0,
      ]);

      // 複数ページへ確実に分割される大きさの合成 JPEG 画像
      final syntheticJpeg = Uint8List(6400)
        ..[0] = 0xFF
        ..[1] = 0xD8
        ..[2] = 0xFF
        ..[3] = 0xE0;
      for (var i = 4; i < syntheticJpeg.length; i++) {
        syntheticJpeg[i] = (i * 17) & 0xFF;
      }
      syntheticJpeg[syntheticJpeg.length - 2] = 0xFF;
      syntheticJpeg[syntheticJpeg.length - 1] = 0xD9;

      final flacPic = _buildFlacPictureBlock(
        pictureType: 3,
        mimeType: 'image/jpeg',
        imageBytes: syntheticJpeg,
      );
      final tagsPacket = _buildVorbisCommentPacket(
        vendor: 'test-muxer',
        comments: [
          'TITLE=Synth Track',
          'ARTIST=Synth Artist',
          'ALBUM=Synth Album',
          'METADATA_BLOCK_PICTURE=${base64Encode(flacPic)}',
        ],
      );

      const serial = 0x12345678;
      final pages = <Uint8List>[
        _buildOggPage(
          headerType: 0x02,
          granuleLow: 0,
          serial: serial,
          sequence: 0,
          payload: headPayload,
        ),
      ];

      // 巨大 OpusTags を複数ページ（末尾は継続フラグ付きの空ページを含む）に分割
      const chunkSize = 4080; // 255 * 16
      var seq = 1;
      for (var offset = 0; offset < tagsPacket.length; offset += chunkSize) {
        final end = (offset + chunkSize).clamp(0, tagsPacket.length);
        final chunk = Uint8List.sublistView(tagsPacket, offset, end);
        pages.add(
          _buildOggPage(
            headerType: offset == 0 ? 0x00 : 0x01,
            granuleLow: offset == 0 ? 0 : -1,
            serial: serial,
            sequence: seq++,
            payload: chunk,
          ),
        );
      }
      // 非標準な 0 バイト継続終端ページ
      pages.add(
        _buildOggPage(
          headerType: 0x01,
          granuleLow: 0,
          serial: serial,
          sequence: seq++,
          payload: Uint8List(0),
          segmentTableOverride: const [0],
        ),
      );

      final audioPayload1 = Uint8List.fromList(List.generate(120, (i) => i));
      final audioPayload2 = Uint8List.fromList(
        List.generate(96, (i) => 255 - i),
      );
      pages.add(
        _buildOggPage(
          headerType: 0x00,
          granuleLow: 24000,
          serial: serial,
          sequence: seq++,
          payload: audioPayload1,
        ),
      );
      pages.add(
        _buildOggPage(
          headerType: 0x04,
          granuleLow: 48000,
          serial: serial,
          sequence: seq++,
          payload: audioPayload2,
        ),
      );

      final inputBytes = _concat(pages);
      final result = OggOpusSanitizer.sanitize(inputBytes);

      expect(result.wasSanitized, isTrue);
      expect(result.title, 'Synth Track');
      expect(result.artist, 'Synth Artist');
      expect(result.album, 'Synth Album');
      expect(result.coverArtMimeType, 'image/jpeg');
      expect(result.coverArtBytes, orderedEquals(syntheticJpeg));

      // 出力ストリームの全ページ構造・連番・CRC・音声ペイロード保持を検証
      final parsedPages = _scanOggPages(result.audioBytes);
      expect(parsedPages.length, 4);
      expect(parsedPages[0].sequence, 0);
      expect(parsedPages[1].sequence, 1);
      expect(parsedPages[2].sequence, 2);
      expect(parsedPages[3].sequence, 3);

      for (final p in parsedPages) {
        expect(p.storedCrc, p.computedCrc);
      }

      expect(ascii.decode(parsedPages[1].payload.sublist(0, 8)), 'OpusTags');
      expect(parsedPages[1].payload.length, 16);
      expect(parsedPages[2].payload, orderedEquals(audioPayload1));
      expect(parsedPages[3].payload, orderedEquals(audioPayload2));
    });

    test('passes through compact single-page OpusTags without rewriting', () {
      const serial = 0xAABBCCDD;
      final headPage = _buildOggPage(
        headerType: 0x02,
        granuleLow: 0,
        serial: serial,
        sequence: 0,
        payload: Uint8List.fromList([...ascii.encode('OpusHead'), 1, 2, 0, 0]),
      );
      final tagsPage = _buildOggPage(
        headerType: 0x00,
        granuleLow: 0,
        serial: serial,
        sequence: 1,
        payload: _buildVorbisCommentPacket(
          vendor: 'mini',
          comments: ['TITLE=Mini Song'],
        ),
      );
      final audioPage = _buildOggPage(
        headerType: 0x04,
        granuleLow: 960,
        serial: serial,
        sequence: 2,
        payload: Uint8List.fromList([1, 2, 3, 4]),
      );

      final raw = _concat([headPage, tagsPage, audioPage]);
      final result = OggOpusSanitizer.sanitize(raw);

      expect(result.wasSanitized, isFalse);
      expect(result.title, 'Mini Song');
      expect(result.audioBytes, same(raw));
    });

    test('passes through non-Ogg audio data safely', () {
      final mp3Bytes = Uint8List.fromList([0x49, 0x44, 0x33, 0x03, 0x00, 0x00]);
      final result = OggOpusSanitizer.sanitize(mp3Bytes);

      expect(result.wasSanitized, isFalse);
      expect(result.coverArtBytes, isNull);
      expect(result.audioBytes, same(mp3Bytes));
    });
  });
}

Uint8List _buildFlacPictureBlock({
  required int pictureType,
  required String mimeType,
  required Uint8List imageBytes,
}) {
  final mimeBytes = ascii.encode(mimeType);
  final out = BytesBuilder(copy: false)
    ..add(_uint32BE(pictureType))
    ..add(_uint32BE(mimeBytes.length))
    ..add(mimeBytes)
    ..add(_uint32BE(0)) // description length
    ..add(_uint32BE(64)) // width
    ..add(_uint32BE(64)) // height
    ..add(_uint32BE(24)) // depth
    ..add(_uint32BE(0)) // indexed colors
    ..add(_uint32BE(imageBytes.length))
    ..add(imageBytes);
  return out.toBytes();
}

Uint8List _buildVorbisCommentPacket({
  required String vendor,
  required List<String> comments,
}) {
  final vendorBytes = utf8.encode(vendor);
  final out = BytesBuilder(copy: false)
    ..add(ascii.encode('OpusTags'))
    ..add(_uint32LE(vendorBytes.length))
    ..add(vendorBytes)
    ..add(_uint32LE(comments.length));

  for (final c in comments) {
    final bytes = utf8.encode(c);
    out
      ..add(_uint32LE(bytes.length))
      ..add(bytes);
  }
  return out.toBytes();
}

Uint8List _buildOggPage({
  required int headerType,
  required int granuleLow,
  required int serial,
  required int sequence,
  required Uint8List payload,
  List<int>? segmentTableOverride,
}) {
  final segTable = segmentTableOverride ?? _segmentLacing(payload.length);
  final page = Uint8List(27 + segTable.length + payload.length);
  page.setRange(0, 4, ascii.encode('OggS'));
  page[4] = 0;
  page[5] = headerType & 0xFF;
  if (granuleLow < 0) {
    for (var i = 6; i < 14; i++) {
      page[i] = 0xFF;
    }
  } else {
    _writeUint32LE(page, 6, granuleLow);
  }
  _writeUint32LE(page, 14, serial);
  _writeUint32LE(page, 18, sequence);
  page[26] = segTable.length;
  for (var i = 0; i < segTable.length; i++) {
    page[27 + i] = segTable[i];
  }
  page.setRange(27 + segTable.length, page.length, payload);

  final crc = OggOpusSanitizer.computeOggCrc32(page, 0, page.length);
  _writeUint32LE(page, 22, crc);
  return page;
}

List<int> _segmentLacing(int payloadLen) {
  if (payloadLen == 0) {
    return const [0];
  }
  final out = <int>[];
  var remaining = payloadLen;
  while (remaining >= 255) {
    out.add(255);
    remaining -= 255;
  }
  out.add(remaining);
  return out;
}

List<({int sequence, int storedCrc, int computedCrc, Uint8List payload})>
_scanOggPages(Uint8List data) {
  final pages =
      <({int sequence, int storedCrc, int computedCrc, Uint8List payload})>[];
  var pos = 0;
  while (pos < data.length) {
    expect(ascii.decode(data.sublist(pos, pos + 4)), 'OggS');
    final seq = _readUint32LE(data, pos + 18);
    final storedCrc = _readUint32LE(data, pos + 22);
    final numSegs = data[pos + 26];
    var payloadLen = 0;
    for (var i = 0; i < numSegs; i++) {
      payloadLen += data[pos + 27 + i];
    }
    final payloadStart = pos + 27 + numSegs;
    final totalLen = 27 + numSegs + payloadLen;
    final computedCrc = OggOpusSanitizer.computeOggCrc32(data, pos, totalLen);
    pages.add((
      sequence: seq,
      storedCrc: storedCrc,
      computedCrc: computedCrc,
      payload: Uint8List.sublistView(
        data,
        payloadStart,
        payloadStart + payloadLen,
      ),
    ));
    pos += totalLen;
  }
  return pages;
}

Uint8List _concat(List<Uint8List> chunks) {
  final builder = BytesBuilder(copy: false);
  for (final c in chunks) {
    builder.add(c);
  }
  return builder.toBytes();
}

Uint8List _uint32LE(int value) {
  final v = value & 0xFFFFFFFF;
  return Uint8List.fromList([
    v & 0xFF,
    (v >>> 8) & 0xFF,
    (v >>> 16) & 0xFF,
    (v >>> 24) & 0xFF,
  ]);
}

Uint8List _uint32BE(int value) {
  final v = value & 0xFFFFFFFF;
  return Uint8List.fromList([
    (v >>> 24) & 0xFF,
    (v >>> 16) & 0xFF,
    (v >>> 8) & 0xFF,
    v & 0xFF,
  ]);
}

int _readUint32LE(Uint8List data, int offset) {
  return (data[offset] |
          (data[offset + 1] << 8) |
          (data[offset + 2] << 16) |
          (data[offset + 3] << 24)) &
      0xFFFFFFFF;
}

void _writeUint32LE(Uint8List data, int offset, int value) {
  final v = value & 0xFFFFFFFF;
  data[offset] = v & 0xFF;
  data[offset + 1] = (v >>> 8) & 0xFF;
  data[offset + 2] = (v >>> 16) & 0xFF;
  data[offset + 3] = (v >>> 24) & 0xFF;
}
