/// مبلغ بأصغر وحدة؛ يُعرض منسّقاً في PDF وكرقم في Excel.
class Money {
  const Money(this.minor);
  final int minor;
}

class ReportTable {
  const ReportTable(this.title, this.headers, this.rows, {this.footer});
  final String title;
  final List<String> headers;
  final List<List<Object?>> rows;

  /// صف إجماليات اختياري.
  final List<Object?>? footer;
}

class ReportRequest {
  const ReportRequest({
    required this.kind,
    required this.from,
    required this.to,
    this.shopId,
    required this.scopeLabel,
  });

  /// daily | monthly
  final String kind;

  /// [from] شاملة و[to] غير شاملة.
  final DateTime from;
  final DateTime to;
  final int? shopId;
  final String scopeLabel;

  bool get isDaily => kind == 'daily';
}

class ReportData {
  const ReportData({
    required this.title,
    required this.scopeLabel,
    required this.periodLabel,
    required this.generatedAt,
    required this.summary,
    required this.tables,
    this.currency = '',
  });
  final String title;
  final String scopeLabel;
  final String periodLabel;
  final DateTime generatedAt;
  final List<MapEntry<String, Object?>> summary;
  final List<ReportTable> tables;
  final String currency;
}
