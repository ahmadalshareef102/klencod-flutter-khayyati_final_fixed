import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/constants.dart';
import '../../core/dates.dart';
import '../../core/permissions.dart';
import '../../core/ui.dart';
import '../../data/providers.dart';
import '../../data/providers_domain.dart';
import 'report_models.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  String _kind = 'daily';
  DateTime _date = dateOnly(DateTime.now());
  int? _shopId;
  bool _init = false;
  bool _busy = false;

  ReportRequest _request(String scopeLabel) {
    if (_kind == 'daily') {
      return ReportRequest(
          kind: 'daily',
          from: _date,
          to: _date.add(const Duration(days: 1)),
          shopId: _shopId,
          scopeLabel: scopeLabel);
    }
    return ReportRequest(
        kind: 'monthly',
        from: DateTime(_date.year, _date.month, 1),
        to: DateTime(_date.year, _date.month + 1, 1),
        shopId: _shopId,
        scopeLabel: scopeLabel);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1),
    );
    if (d != null) setState(() => _date = dateOnly(d));
  }

  Future<void> _excel(ReportRequest req) async {
    setState(() => _busy = true);
    await guard(context, () async {
      final actor = ref.read(sessionProvider).user!.id;
      final bytes = await ref.read(reportServiceProvider).xlsx(actor, req);
      final dir = await getTemporaryDirectory();
      final name = 'report-${req.kind}-${req.from.year}${req.from.month.toString().padLeft(2, '0')}${req.from.day.toString().padLeft(2, '0')}.xlsx';
      final file = File('${dir.path}/$name');
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles([
        XFile(file.path,
            mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
      ], subject: name);
    });
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    if (!canManageFinance(session.user)) {
      return Scaffold(
          appBar: AppBar(title: const Text('التقارير')),
          body: const Center(child: Text('ليست لديك صلاحية عرض التقارير')));
    }
    final shops = ref.watch(shopsProvider).valueOrNull ?? const [];
    if (!_init && shops.isNotEmpty) {
      _init = true;
      _shopId = session.isAdmin ? session.shopId : session.user!.shopId;
    }
    final scopeLabel = _shopId == null
        ? 'الإجمالي'
        : shops.where((s) => s.id == _shopId).map((s) => s.name).join();
    final req = _request(scopeLabel);

    return Scaffold(
      appBar: AppBar(title: const Text('التقارير')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'daily', label: Text('تقرير يومي')),
              ButtonSegment(value: 'monthly', label: Text('تقرير شهري')),
            ],
            selected: {_kind},
            onSelectionChanged: (v) => setState(() => _kind = v.first),
          ),
          const SizedBox(height: 14),
          Card(
            child: ListTile(
              leading: const Icon(Icons.calendar_month_outlined),
              title: Text(_kind == 'daily' ? 'اليوم: ${fmtDate(_date)}' : 'الشهر: ${_date.month}/${_date.year}'),
              trailing: const Icon(Icons.edit_calendar_outlined),
              onTap: _pickDate,
            ),
          ),
          if (session.isAdmin && shops.length == 2) ...[
            const SizedBox(height: 6),
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                const ButtonSegment(value: 0, label: Text('الإجمالي')),
                for (final s in shops)
                  ButtonSegment(
                      value: s.id,
                      label: Text(s.type == ShopTypes.men ? 'الرجالي' : 'العبايات')),
              ],
              selected: {_shopId ?? 0},
              onSelectionChanged: (v) => setState(() => _shopId = v.first == 0 ? null : v.first),
            ),
          ],
          const SizedBox(height: 18),
          Text(
              _kind == 'daily'
                  ? 'يشمل: الطلبات الجديدة، التسليمات، المدفوعات، المصروفات، الديون.'
                  : 'يشمل: أداء العاملين، المصروفات حسب الفئة، المخزون، الديون، الطلبات، مع الملخص المالي والأرباح.',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _busy ? null : () => context.push('/reports/preview', extra: req),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('معاينة وطباعة ومشاركة (PDF)'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _excel(req),
            icon: _busy
                ? const SizedBox(
                    width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.table_chart_outlined),
            label: const Text('تصدير ومشاركة Excel'),
          ),
        ],
      ),
    );
  }
}

class ReportPreviewScreen extends ConsumerWidget {
  const ReportPreviewScreen({super.key, required this.request});
  final ReportRequest request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final svc = ref.read(reportServiceProvider);
    final actor = ref.read(sessionProvider).user!.id;
    return Scaffold(
      appBar: AppBar(title: Text(request.isDaily ? 'التقرير اليومي' : 'التقرير الشهري')),
      body: PdfPreview(
        build: (format) => svc.pdf(actor, request),
        canChangeOrientation: false,
        canChangePageFormat: false,
        canDebug: false,
        pdfFileName: 'report-${request.kind}.pdf',
      ),
    );
  }
}
