import 'dart:typed_data';

import '../../core/xlsx_writer.dart';
import '../../data/db/app_database.dart';
import '../invoices/invoice_pdf.dart';
import '../invoices/invoice_service.dart';
import 'report_models.dart';
import 'report_pdf.dart';
import 'reports_repository.dart';

class ReportService {
  ReportService(this.db, {this.fontLoader = loadAssetFonts});
  final AppDatabase db;
  final Future<PdfFonts> Function() fontLoader;

  Future<ReportData> data(int actorId, ReportRequest r) => ReportsRepository(db).build(actorId, r);

  Future<Uint8List> pdf(int actorId, ReportRequest r) async =>
      buildReportPdf(await data(actorId, r), await fontLoader());

  Future<Uint8List> xlsx(int actorId, ReportRequest r) async {
    final d = await data(actorId, r);
    Object? cell(Object? v) {
      if (v == null) return null;
      if (v is Money) return v.minor / 100;
      if (v is num) return v;
      return '$v';
    }

    final sheets = <XlsxSheet>[
      XlsxSheet('ملخص', [
        [d.title, d.scopeLabel],
        ['الفترة', d.periodLabel],
        ['البند', 'القيمة'],
        for (final e in d.summary) [e.key, cell(e.value)],
      ], headerRows: 3),
      for (final t in d.tables)
        XlsxSheet(t.title, [
          t.headers,
          for (final r in t.rows) [for (final c in r) cell(c)],
          if (t.footer != null) [for (final c in t.footer!) cell(c)],
        ]),
    ];
    return buildXlsx(sheets);
  }
}
