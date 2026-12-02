import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/dates.dart';
import '../../core/money.dart';
import '../invoices/invoice_pdf.dart';
import 'report_models.dart';

const _burgundy = PdfColor.fromInt(0xFF7A1531);
const _gold = PdfColor.fromInt(0xFFC9A24A);
const _cream = PdfColor.fromInt(0xFFF6EBD3);
const _rtl = pw.TextDirection.rtl;

String reportCell(Object? v, String currency) {
  if (v == null) return '-';
  if (v is Money) {
    return currency.isEmpty ? formatMoney(v.minor) : '${formatMoney(v.minor)} $currency';
  }
  return '$v';
}

pw.Widget _txt(String s, {double size = 9, bool bold = false, PdfColor? color, pw.TextAlign align = pw.TextAlign.right}) {
  return pw.Text(
    s,
    textDirection: _rtl,
    textAlign: align,
    style: pw.TextStyle(
      fontSize: size,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
      color: color,
    ),
  );
}

pw.Widget _row(List<String> cells, {bool header = false, bool alt = false, bool footer = false}) {
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    color: header ? _burgundy : (footer ? _cream : (alt ? const PdfColor.fromInt(0xFFFBF6EA) : null)),
    child: pw.Row(
      children: [
        for (final c in cells)
          pw.Expanded(
            child: _txt(c,
                size: 8.5,
                bold: header || footer,
                color: header ? PdfColors.white : null),
          ),
      ],
    ),
  );
}

Future<Uint8List> buildReportPdf(ReportData d, PdfFonts fonts) async {
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(
      base: pw.Font.ttf(fonts.regular),
      bold: pw.Font.ttf(fonts.bold),
    ),
  );
  final cur = d.currency;
  final format = _a4();

  doc.addPage(
    pw.MultiPage(
      pageTheme: pw.PageTheme(
        pageFormat: format,
        margin: const pw.EdgeInsets.symmetric(horizontal: 28, vertical: 26),
        textDirection: _rtl,
      ),
      header: (ctx) => pw.Directionality(
        textDirection: _rtl,
        child: pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 10),
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(color: _burgundy, borderRadius: pw.BorderRadius.circular(8)),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              _txt('${d.title} • ${d.scopeLabel}', size: 15, bold: true, color: PdfColors.white),
              _txt('الفترة: ${d.periodLabel}', size: 10, color: _cream),
            ],
          ),
        ),
      ),
      footer: (ctx) => pw.Directionality(
        textDirection: _rtl,
        child: pw.Row(
          children: [
            pw.Expanded(child: _txt('أُنشئ في ${fmtDateTime(d.generatedAt)} • خياطتي', size: 8)),
            pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8)),
          ],
        ),
      ),
      build: (ctx) => [
        pw.Directionality(
          textDirection: _rtl,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              _txt('الملخص المالي', size: 13, bold: true, color: _burgundy),
              pw.Container(height: 1.5, color: _gold, margin: const pw.EdgeInsets.symmetric(vertical: 4)),
              for (var i = 0; i < d.summary.length; i++)
                _row([d.summary[i].key, reportCell(d.summary[i].value, cur)], alt: i.isOdd),
              pw.SizedBox(height: 14),
            ],
          ),
        ),
        for (final t in d.tables) ..._tableWidgets(t, cur),
      ],
    ),
  );
  return doc.save();
}

PdfPageFormat _a4() => PdfPageFormat.a4;

List<pw.Widget> _tableWidgets(ReportTable t, String cur) {
  return [
    pw.Directionality(
      textDirection: _rtl,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.SizedBox(height: 8),
          _txt(t.title, size: 13, bold: true, color: _burgundy),
          pw.Container(height: 1.5, color: _gold, margin: const pw.EdgeInsets.symmetric(vertical: 4)),
          _row(t.headers, header: true),
          if (t.rows.isEmpty) pw.Padding(padding: const pw.EdgeInsets.all(8), child: _txt('لا توجد بيانات')),
        ],
      ),
    ),
    for (var i = 0; i < t.rows.length; i++)
      pw.Directionality(
        textDirection: _rtl,
        child: _row([for (final c in t.rows[i]) reportCell(c, cur)], alt: i.isOdd),
      ),
    if (t.footer != null)
      pw.Directionality(
        textDirection: _rtl,
        child: _row([for (final c in t.footer!) c == null ? '' : reportCell(c, cur)], footer: true),
      ),
  ];
}
