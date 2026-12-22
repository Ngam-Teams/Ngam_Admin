import 'dart:convert';
import 'dart:typed_data';

/// Pure-Dart, zero-dependency ID3v2.3 / ID3v2.4 metadata parser for MP3 files.
/// Works identically on Flutter Web (--wasm & dart2js), Android, iOS, and Desktop.
class Mp3Metadata {
  final String? title;
  final String? artist;
  final String? album;
  final Uint8List? coverBytes;
  final String? coverMimeType;

  const Mp3Metadata({
    this.title,
    this.artist,
    this.album,
    this.coverBytes,
    this.coverMimeType,
  });

  static Mp3Metadata parse(Uint8List bytes) {
    try {
      if (bytes.length < 10) return const Mp3Metadata();
      // Check "ID3" header
      if (bytes[0] != 0x49 || bytes[1] != 0x44 || bytes[2] != 0x33) {
        return const Mp3Metadata();
      }
      final version = bytes[3]; // 3 = ID3v2.3, 4 = ID3v2.4
      if (version != 3 && version != 4) return const Mp3Metadata();

      final flags = bytes[5];
      final tagSize = _readSynchsafeInt(bytes, 6);
      final endOffset = (10 + tagSize).clamp(10, bytes.length);

      int offset = 10;
      // Skip extended header if present (bit 6)
      if ((flags & 0x40) != 0 && offset + 4 <= endOffset) {
        final extSize = version == 4
            ? _readSynchsafeInt(bytes, offset)
            : _readUint32(bytes, offset) + 4;
        offset += extSize;
      }

      String? title;
      String? artist;
      String? album;
      Uint8List? coverBytes;
      String? coverMime;

      while (offset + 10 <= endOffset) {
        // Padding (0x00) marks end of frames
        if (bytes[offset] == 0) break;

        final frameId = ascii.decode(bytes.sublist(offset, offset + 4), allowInvalid: true);
        final frameSize = version == 4
            ? _readSynchsafeInt(bytes, offset + 4)
            : _readUint32(bytes, offset + 4);
        offset += 10; // frame header (4 id + 4 size + 2 flags)

        if (frameSize <= 0 || offset + frameSize > endOffset) break;

        final frameData = bytes.sublist(offset, offset + frameSize);
        offset += frameSize;

        if (frameId == 'TIT2' && title == null) {
          final v = _decodeTextFrame(frameData);
          if (v.isNotEmpty) title = v;
        } else if (frameId == 'TPE1' && artist == null) {
          final v = _decodeTextFrame(frameData);
          if (v.isNotEmpty) artist = v;
        } else if (frameId == 'TALB' && album == null) {
          final v = _decodeTextFrame(frameData);
          if (v.isNotEmpty) album = v;
        } else if (frameId == 'APIC' && coverBytes == null) {
          final parsed = _decodeApicFrame(frameData);
          if (parsed != null) {
            coverMime = parsed.$1;
            coverBytes = parsed.$2;
          }
        }
      }

      return Mp3Metadata(
        title: title,
        artist: artist,
        album: album,
        coverBytes: coverBytes,
        coverMimeType: coverMime,
      );
    } catch (_) {
      return const Mp3Metadata();
    }
  }

  static int _readSynchsafeInt(Uint8List b, int offset) {
    return ((b[offset] & 0x7F) << 21) |
        ((b[offset + 1] & 0x7F) << 14) |
        ((b[offset + 2] & 0x7F) << 7) |
        (b[offset + 3] & 0x7F);
  }

  static int _readUint32(Uint8List b, int offset) {
    return (b[offset] << 24) |
        (b[offset + 1] << 16) |
        (b[offset + 2] << 8) |
        b[offset + 3];
  }

  static String _decodeTextFrame(Uint8List data) {
    if (data.length <= 1) return '';
    final encoding = data[0];
    final payload = data.sublist(1);
    String raw;
    if (encoding == 0) {
      // ISO-8859-1
      raw = latin1.decode(payload, allowInvalid: true);
    } else if (encoding == 3) {
      // UTF-8
      raw = utf8.decode(payload, allowMalformed: true);
    } else if (encoding == 1 || encoding == 2) {
      // UTF-16 (with or without BOM)
      raw = _decodeUtf16(payload, bigEndianDefault: encoding == 2);
    } else {
      raw = utf8.decode(payload, allowMalformed: true);
    }
    return raw.replaceAll('\x00', '').trim();
  }

  static String _decodeUtf16(Uint8List bytes, {required bool bigEndianDefault}) {
    if (bytes.length < 2) return '';
    int start = 0;
    bool bigEndian = bigEndianDefault;
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
      bigEndian = false;
      start = 2;
    } else if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
      bigEndian = true;
      start = 2;
    }
    final codeUnits = <int>[];
    for (int i = start; i + 1 < bytes.length; i += 2) {
      final cu = bigEndian
          ? ((bytes[i] << 8) | bytes[i + 1])
          : ((bytes[i + 1] << 8) | bytes[i]);
      if (cu == 0) break;
      codeUnits.add(cu);
    }
    return String.fromCharCodes(codeUnits);
  }

  static (String, Uint8List)? _decodeApicFrame(Uint8List data) {
    if (data.length < 6) return null;
    final encoding = data[0];
    int i = 1;
    // Read null-terminated MIME type
    final mimeStart = i;
    while (i < data.length && data[i] != 0) {
      i++;
    }
    if (i >= data.length) return null;
    String mime = ascii.decode(data.sublist(mimeStart, i), allowInvalid: true).trim().toLowerCase();
    if (mime.isEmpty || !mime.startsWith('image/')) {
      mime = 'image/jpeg';
    }
    i++; // skip null terminator
    if (i >= data.length) return null;
    i++; // skip picture type byte (e.g. 0x03 = Cover front)

    // Skip null-terminated description (1-byte null for Latin1/UTF-8, 2-byte null for UTF-16)
    if (encoding == 1 || encoding == 2) {
      while (i + 1 < data.length && !(data[i] == 0 && data[i + 1] == 0)) {
        i += 2;
      }
      i += 2;
    } else {
      while (i < data.length && data[i] != 0) {
        i++;
      }
      i++;
    }

    if (i >= data.length) return null;
    final imgBytes = data.sublist(i);
    if (imgBytes.length < 32) return null;
    return (mime, imgBytes);
  }
}
