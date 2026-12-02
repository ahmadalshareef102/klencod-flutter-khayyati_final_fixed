import 'dart:convert';
import 'dart:typed_data';

import 'zip_util.dart';

class XlsxSheet {
  const XlsxSheet(this.name, this.rows, {this.headerRows = 1});
  final String name;

  /// القيم: String أو num أو null.
  final List<List<Object?>> rows;

  /// عدد الصفوف الأولى المنسّقة كترويسة (غامقة وبخلفية).
  final int headerRows;
}

String _esc(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r < 0x20 && r != 9 && r != 10 && r != 13) continue;
    switch (r) {
      case 0x26:
        b.write('&amp;');
      case 0x3C:
        b.write('&lt;');
      case 0x3E:
        b.write('&gt;');
      case 0x22:
        b.write('&quot;');
      default:
        b.writeCharCode(r);
    }
  }
  return b.toString();
}

String _colName(int index) {
  var n = index + 1;
  final b = StringBuffer();
  while (n > 0) {
    final r = (n - 1) % 26;
    b.write(String.fromCharCode(65 + r));
    n = (n - 1) ~/ 26;
  }
  return b.toString().split('').reversed.join();
}

String _sheetName(String raw, int i) {
  var n = raw.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
  if (n.isEmpty) n = 'ورقة ${i + 1}';
  return n.length > 31 ? n.substring(0, 31) : n;
}

const _ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _pkgRel = 'http://schemas.openxmlformats.org/package/2006/relationships';

/// ينشئ ملف XLSX حقيقياً (أوراق من اليمين لليسار) بدون أي مكتبة خارجية.
Uint8List buildXlsx(List<XlsxSheet> sheets) {
  final files = <ZipEntry>[];
  Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));

  final overrides = StringBuffer();
  final wbSheets = StringBuffer();
  final wbRels = StringBuffer();
  for (var i = 0; i < sheets.length; i++) {
    final id = i + 1;
    overrides.write(
        '<Override PartName="/xl/worksheets/sheet$id.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
    wbSheets.write(
        '<sheet name="${_esc(_sheetName(sheets[i].name, i))}" sheetId="$id" r:id="rId$id"/>');
    wbRels.write(
        '<Relationship Id="rId$id" Type="$_rel/worksheet" Target="worksheets/sheet$id.xml"/>');
  }
  final stylesId = sheets.length + 1;
  wbRels.write('<Relationship Id="rId$stylesId" Type="$_rel/styles" Target="styles.xml"/>');

  files.add(ZipEntry(
      '[Content_Types].xml',
      bytes('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
          '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
          '$overrides</Types>')));
  files.add(ZipEntry(
      '_rels/.rels',
      bytes('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="$_pkgRel">'
          '<Relationship Id="rId1" Type="$_rel/officeDocument" Target="xl/workbook.xml"/>'
          '</Relationships>')));
  files.add(ZipEntry(
      'xl/workbook.xml',
      bytes('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<workbook xmlns="$_ns" xmlns:r="$_rel"><sheets>$wbSheets</sheets></workbook>')));
  files.add(ZipEntry(
      'xl/_rels/workbook.xml.rels',
      bytes('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="$_pkgRel">$wbRels</Relationships>')));
  files.add(ZipEntry(
      'xl/styles.xml',
      bytes('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<styleSheet xmlns="$_ns">'
          '<fonts count="2"><font><sz val="11"/><name val="Arial"/></font>'
          '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Arial"/></font></fonts>'
          '<fills count="3"><fill><patternFill patternType="none"/></fill>'
          '<fill><patternFill patternType="gray125"/></fill>'
          '<fill><patternFill patternType="solid"><fgColor rgb="FF7A1531"/><bgColor indexed="64"/></patternFill></fill></fills>'
          '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
          '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
          '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
          '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/></cellXfs>'
          '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
          '</styleSheet>')));

  for (var i = 0; i < sheets.length; i++) {
    final s = sheets[i];
    final cols = s.rows.fold<int>(1, (m, r) => r.length > m ? r.length : m);
    final sb = StringBuffer(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="$_ns">'
        '<sheetViews><sheetView rightToLeft="1" workbookViewId="0"/></sheetViews><cols>');
    for (var c = 1; c <= cols; c++) {
      sb.write('<col min="$c" max="$c" width="22" customWidth="1"/>');
    }
    sb.write('</cols><sheetData>');
    for (var r = 0; r < s.rows.length; r++) {
      sb.write('<row r="${r + 1}">');
      for (var c = 0; c < s.rows[r].length; c++) {
        final v = s.rows[r][c];
        if (v == null) continue;
        final ref = '${_colName(c)}${r + 1}';
        final style = r < s.headerRows ? ' s="1"' : '';
        if (v is num && v.isFinite) {
          sb.write('<c r="$ref"$style><v>$v</v></c>');
        } else {
          sb.write('<c r="$ref"$style t="inlineStr"><is><t xml:space="preserve">${_esc('$v')}</t></is></c>');
        }
      }
      sb.write('</row>');
    }
    sb.write('</sheetData></worksheet>');
    files.add(ZipEntry('xl/worksheets/sheet${i + 1}.xml', bytes(sb.toString())));
  }
  return zipStore(files);
}
