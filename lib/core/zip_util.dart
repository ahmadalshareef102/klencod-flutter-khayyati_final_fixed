import 'dart:convert';
import 'dart:typed_data';

/// ZIP بدون ضغط (store) — يكفي للنسخ الاحتياطي وملفات XLSX، وبدون أي اعتماد خارجي.
class ZipEntry {
  const ZipEntry(this.name, this.data);
  final String name;
  final Uint8List data;
}

final List<int> _crcTable = () {
  final t = List<int>.filled(256, 0);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1);
    }
    t[n] = c;
  }
  return t;
}();

int crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

Uint8List zipStore(List<ZipEntry> entries) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  var offset = 0;

  void u16(BytesBuilder b, int v) =>
      b.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(BytesBuilder b, int v) =>
      b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);

  for (final e in entries) {
    final name = utf8.encode(e.name);
    final crc = crc32(e.data);
    final size = e.data.length;

    u32(out, 0x04034b50);
    u16(out, 20); // version needed
    u16(out, 0x0800); // UTF-8 names
    u16(out, 0); // store
    u16(out, 0); // time
    u16(out, 0x21); // date 1980-01-01
    u32(out, crc);
    u32(out, size);
    u32(out, size);
    u16(out, name.length);
    u16(out, 0);
    out.add(name);
    out.add(e.data);

    u32(central, 0x02014b50);
    u16(central, 20);
    u16(central, 20);
    u16(central, 0x0800);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0x21);
    u32(central, crc);
    u32(central, size);
    u32(central, size);
    u16(central, name.length);
    u16(central, 0); // extra
    u16(central, 0); // comment
    u16(central, 0); // disk
    u16(central, 0); // internal attrs
    u32(central, 0); // external attrs
    u32(central, offset);
    central.add(name);

    offset += 30 + name.length + size;
  }

  final cd = central.toBytes();
  out.add(cd);
  u32(out, 0x06054b50);
  u16(out, 0);
  u16(out, 0);
  u16(out, entries.length);
  u16(out, entries.length);
  u32(out, cd.length);
  u32(out, offset);
  u16(out, 0);
  return out.toBytes();
}

/// يقرأ ملف ZIP أنتجته [zipStore] (بدون ضغط). يرمي FormatException عند أي خلل.
List<ZipEntry> unzipStore(Uint8List bytes) {
  if (bytes.length < 22) throw const FormatException('ملف قصير جداً');
  final bd = ByteData.sublistView(bytes);
  var eocd = -1;
  for (var i = bytes.length - 22; i >= 0 && i >= bytes.length - 22 - 65535; i--) {
    if (bd.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw const FormatException('ليس ملف ZIP');
  final count = bd.getUint16(eocd + 10, Endian.little);
  var p = bd.getUint32(eocd + 16, Endian.little);
  final out = <ZipEntry>[];
  for (var i = 0; i < count; i++) {
    if (p + 46 > bytes.length || bd.getUint32(p, Endian.little) != 0x02014b50) {
      throw const FormatException('سجل مركزي تالف');
    }
    final method = bd.getUint16(p + 10, Endian.little);
    final crc = bd.getUint32(p + 16, Endian.little);
    final size = bd.getUint32(p + 24, Endian.little);
    final nameLen = bd.getUint16(p + 28, Endian.little);
    final extraLen = bd.getUint16(p + 30, Endian.little);
    final commentLen = bd.getUint16(p + 32, Endian.little);
    final localOffset = bd.getUint32(p + 42, Endian.little);
    if (method != 0) throw const FormatException('ضغط غير مدعوم');
    final name = utf8.decode(bytes.sublist(p + 46, p + 46 + nameLen));
    if (localOffset + 30 > bytes.length ||
        bd.getUint32(localOffset, Endian.little) != 0x04034b50) {
      throw const FormatException('ترويسة محلية تالفة');
    }
    final lNameLen = bd.getUint16(localOffset + 26, Endian.little);
    final lExtraLen = bd.getUint16(localOffset + 28, Endian.little);
    final start = localOffset + 30 + lNameLen + lExtraLen;
    if (start + size > bytes.length) throw const FormatException('ملف مقطوع');
    final data = Uint8List.sublistView(bytes, start, start + size);
    if (crc32(data) != crc) throw FormatException('فشل التحقق من الملف: $name');
    out.add(ZipEntry(name, data));
    p += 46 + nameLen + extraLen + commentLen;
  }
  return out;
}
