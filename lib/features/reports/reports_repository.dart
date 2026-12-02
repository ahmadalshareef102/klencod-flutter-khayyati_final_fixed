import 'package:drift/drift.dart';

import '../../core/dates.dart';
import '../../core/permissions.dart';
import '../../core/period.dart';
import '../accounts/accounts_repository.dart';
import '../../data/db/app_database.dart';
import '../expenses/expense_repository.dart';
import '../invoices/invoice_models.dart';
import '../orders/order_status.dart';
import '../payments/payment_repository.dart';
import 'report_models.dart';

class ReportsRepository {
  ReportsRepository(this.db);
  final AppDatabase db;

  Expression<bool> _all(List<Expression<bool>> l) => l.reduce((a, b) => a & b);

  Future<ReportData> build(int actorId, ReportRequest req) async {
    await requireFinance(db, actorId);
    final shopId = req.shopId;
    final summary =
        await AccountsRepository(db).watchSummary(shopId: shopId, from: req.from, to: req.to).first;
    final currency = shopId == null ? '' : (await InvoiceSettingsRepository(db).load(shopId)).currency;

    final tables = req.isDaily
        ? [
            await _newOrders(req),
            await _deliveries(req),
            await _payments(req),
            await _expenses(req),
            await _debts(shopId),
          ]
        : [
            await _workers(req),
            await _expensesByCategory(req),
            await _inventory(shopId),
            await _debts(shopId),
            await _newOrders(req),
          ];

    return ReportData(
      title: req.isDaily ? 'التقرير اليومي' : 'التقرير الشهري',
      scopeLabel: req.scopeLabel,
      periodLabel: Period(PeriodKind.custom, req.from, req.to).label,
      generatedAt: DateTime.now(),
      currency: currency,
      summary: [
        MapEntry('الطلبات الجديدة', summary.newOrdersCount),
        MapEntry('قيمة الطلبات الجديدة', Money(summary.newOrdersValue)),
        MapEntry('المحصَّل (الدفعات)', Money(summary.collected)),
        MapEntry('الطلبات المسلَّمة', summary.deliveredCount),
        MapEntry('الإيراد (عند التسليم)', Money(summary.revenue)),
        MapEntry('تكلفة الأقمشة', Money(summary.fabricCost)),
        MapEntry('تكاليف مباشرة (أجور وغيرها)', Money(summary.directCosts)),
        MapEntry('إجمالي الربح', Money(summary.grossProfit)),
        MapEntry('المصروفات التشغيلية', Money(summary.operatingExpenses)),
        MapEntry('هالك الأقمشة', Money(summary.wasteCost)),
        MapEntry('صافي الربح التقديري', Money(summary.netProfit)),
        MapEntry('الديون المتبقية على الزبائن', Money(summary.outstandingDebts)),
        MapEntry('عربونات طلبات لم تُسلَّم', Money(summary.advancesOnOpenOrders)),
      ],
      tables: tables,
    );
  }

  Future<ReportTable> _newOrders(ReportRequest r) async {
    final q = db.select(db.orders).join([
      innerJoin(db.customers, db.customers.id.equalsExp(db.orders.customerId)),
    ])
      ..where(_all([
        db.orders.orderDate.isBiggerOrEqualValue(r.from),
        db.orders.orderDate.isSmallerThanValue(r.to),
        db.orders.status.equals(OrderStatus.cancelled).not(),
        if (r.shopId != null) db.orders.shopId.equals(r.shopId!),
      ]))
      ..orderBy([OrderingTerm.asc(db.orders.orderDate), OrderingTerm.asc(db.orders.id)]);
    final rows = await q.get();
    var total = 0;
    final out = <List<Object?>>[];
    for (final x in rows) {
      final o = x.readTable(db.orders);
      total += o.price;
      out.add([
        o.orderNo,
        x.readTable(db.customers).name,
        o.garmentType ?? '-',
        fmtDate(o.orderDate),
        o.dueDate == null ? '-' : fmtDate(o.dueDate!),
        OrderStatus.label(o.status),
        Money(o.price),
      ]);
    }
    return ReportTable(
      'الطلبات الجديدة',
      const ['رقم الطلب', 'الزبون', 'النوع', 'التاريخ', 'التسليم', 'الحالة', 'السعر'],
      out,
      footer: ['الإجمالي', '', '', '', '', '', Money(total)],
    );
  }

  Future<ReportTable> _deliveries(ReportRequest r) async {
    final h = db.orderStatusHistory;
    final q = db.select(db.orders).join([
      innerJoin(db.customers, db.customers.id.equalsExp(db.orders.customerId)),
      innerJoin(h, h.orderId.equalsExp(db.orders.id)),
    ])
      ..where(_all([
        h.newStatus.equals(OrderStatus.delivered),
        h.changedAt.isBiggerOrEqualValue(r.from),
        h.changedAt.isSmallerThanValue(r.to),
        if (r.shopId != null) db.orders.shopId.equals(r.shopId!),
      ]))
      ..orderBy([OrderingTerm.asc(h.changedAt)]);
    final rows = await q.get();
    var total = 0;
    final out = <List<Object?>>[];
    for (final x in rows) {
      final o = x.readTable(db.orders);
      total += o.price;
      out.add([
        o.orderNo,
        x.readTable(db.customers).name,
        o.garmentType ?? '-',
        fmtDateTime(x.readTable(h).changedAt),
        Money(o.price),
      ]);
    }
    return ReportTable('التسليمات', const ['رقم الطلب', 'الزبون', 'النوع', 'وقت التسليم', 'السعر'], out,
        footer: ['الإجمالي', '', '', '', Money(total)]);
  }

  Future<ReportTable> _payments(ReportRequest r) async {
    final q = db.select(db.payments).join([
      innerJoin(db.orders, db.orders.id.equalsExp(db.payments.orderId)),
      innerJoin(db.customers, db.customers.id.equalsExp(db.payments.customerId)),
    ])
      ..where(_all([
        db.payments.paidAt.isBiggerOrEqualValue(r.from),
        db.payments.paidAt.isSmallerThanValue(r.to),
        db.payments.voidedAt.isNull(),
        if (r.shopId != null) db.payments.shopId.equals(r.shopId!),
      ]))
      ..orderBy([OrderingTerm.asc(db.payments.paidAt), OrderingTerm.asc(db.payments.id)]);
    final rows = await q.get();
    var total = 0;
    final out = <List<Object?>>[];
    for (final x in rows) {
      final p = x.readTable(db.payments);
      total += p.amount;
      out.add([
        p.paymentNo,
        x.readTable(db.orders).orderNo,
        x.readTable(db.customers).name,
        fmtDate(p.paidAt),
        PaymentRepository.methodLabel(p.method),
        Money(p.amount),
      ]);
    }
    return ReportTable('المدفوعات', const ['رقم الدفعة', 'الطلب', 'الزبون', 'التاريخ', 'الطريقة', 'المبلغ'], out,
        footer: ['الإجمالي', '', '', '', '', Money(total)]);
  }

  Future<List<Expense>> _expenseRows(ReportRequest r) {
    return (db.select(db.expenses)
          ..where((e) => _all([
                e.date.isBiggerOrEqualValue(r.from),
                e.date.isSmallerThanValue(r.to),
                e.voidedAt.isNull(),
                if (r.shopId != null) e.shopId.equals(r.shopId!),
              ]))
          ..orderBy([(e) => OrderingTerm.asc(e.date), (e) => OrderingTerm.asc(e.id)]))
        .get();
  }

  Future<ReportTable> _expenses(ReportRequest r) async {
    final list = await _expenseRows(r);
    final total = list.fold<int>(0, (s, e) => s + e.amount);
    return ReportTable(
      'المصروفات',
      const ['الفئة', 'التاريخ', 'الملاحظات', 'المبلغ'],
      [
        for (final e in list)
          [ExpenseCategories.label(e.category), fmtDate(e.date), e.notes ?? '-', Money(e.amount)],
      ],
      footer: ['الإجمالي', '', '', Money(total)],
    );
  }

  Future<ReportTable> _expensesByCategory(ReportRequest r) async {
    final list = await _expenseRows(r);
    final by = <String, int>{};
    for (final e in list) {
      by[e.category] = (by[e.category] ?? 0) + e.amount;
    }
    final total = by.values.fold<int>(0, (s, v) => s + v);
    return ReportTable(
      'المصروفات حسب الفئة',
      const ['الفئة', 'المبلغ'],
      [for (final e in by.entries) [ExpenseCategories.label(e.key), Money(e.value)]],
      footer: ['الإجمالي', Money(total)],
    );
  }

  Future<ReportTable> _debts(int? shopId) async {
    final q = db.select(db.orders).join([
      innerJoin(db.customers, db.customers.id.equalsExp(db.orders.customerId)),
    ])
      ..where(_all([
        db.orders.status.equals(OrderStatus.cancelled).not(),
        if (shopId != null) db.orders.shopId.equals(shopId),
      ]));
    final rows = await q.get();
    final paidRows = await db.customSelect(
      'SELECT order_id, SUM(amount) AS s FROM payments WHERE voided_at IS NULL GROUP BY order_id',
      readsFrom: {db.payments},
    ).get();
    final paid = {for (final r in paidRows) r.read<int>('order_id'): r.read<int>('s')};
    final out = <List<Object?>>[];
    var total = 0;
    for (final x in rows) {
      final o = x.readTable(db.orders);
      final rem = o.price - (paid[o.id] ?? 0);
      if (rem <= 0) continue;
      total += rem;
      out.add([
        x.readTable(db.customers).name,
        x.readTable(db.customers).phone,
        o.orderNo,
        o.dueDate == null ? '-' : fmtDate(o.dueDate!),
        Money(o.price),
        Money(rem),
      ]);
    }
    out.sort((a, b) => (b[5]! as Money).minor.compareTo((a[5]! as Money).minor));
    return ReportTable('الديون المتبقية', const ['الزبون', 'الهاتف', 'الطلب', 'الاستحقاق', 'السعر', 'المتبقي'], out,
        footer: ['الإجمالي', '', '', '', '', Money(total)]);
  }

  Future<ReportTable> _inventory(int? shopId) async {
    final list = await (db.select(db.fabrics)
          ..where((f) => _all([
                f.isArchived.equals(false),
                if (shopId != null) f.shopId.equals(shopId),
              ]))
          ..orderBy([(f) => OrderingTerm.asc(f.name)]))
        .get();
    var total = 0;
    final out = <List<Object?>>[];
    for (final f in list) {
      final value = (f.quantity * f.unitCost).round();
      total += value;
      out.add([
        f.name,
        f.color ?? '-',
        '${f.quantity} ${f.unit}',
        Money(f.unitCost),
        Money(value),
        (f.alertLevel > 0 && f.quantity <= f.alertLevel) ? 'منخفض' : 'جيد',
      ]);
    }
    return ReportTable('المخزون', const ['المادة', 'اللون', 'الكمية', 'سعر الوحدة', 'القيمة', 'الحالة'], out,
        footer: ['إجمالي قيمة المخزون', '', '', '', Money(total), '']);
  }

  Future<ReportTable> _workers(ReportRequest r) async {
    final shop = r.shopId == null ? '' : ' AND u.shop_id = ?';
    final delivered =
        "o.status = 'delivered' AND o.id IN (SELECT h.order_id FROM order_status_history h "
        "WHERE h.new_status = 'delivered' AND h.changed_at >= ? AND h.changed_at < ?)";
    final f = Variable.withDateTime(r.from);
    final t = Variable.withDateTime(r.to);
    final rows = await db.customSelect(
      '''
SELECT u.full_name AS name,
 (SELECT COUNT(*) FROM orders o WHERE o.worker_id = u.id AND o.status != 'cancelled'
    AND o.order_date >= ? AND o.order_date < ?) AS assigned,
 (SELECT COUNT(*) FROM orders o WHERE o.worker_id = u.id AND $delivered) AS delivered,
 (SELECT COALESCE(SUM(o.price), 0) FROM orders o WHERE o.worker_id = u.id AND $delivered) AS revenue,
 (SELECT COALESCE(SUM(c.amount), 0) FROM order_costs c WHERE c.kind = 'labor' AND c.worker_id = u.id
    AND c.created_at >= ? AND c.created_at < ?) AS wages
FROM users u WHERE u.role = 'worker'$shop ORDER BY u.full_name
''',
      variables: [
        f, t, // assigned
        f, t, // delivered count
        f, t, // revenue
        f, t, // wages
        if (r.shopId != null) Variable.withInt(r.shopId!),
      ],
      readsFrom: {db.users, db.orders, db.orderCosts, db.orderStatusHistory},
    ).get();
    return ReportTable(
      'أداء العاملين',
      const ['العامل', 'طلبات مسندة', 'طلبات مُسلَّمة', 'قيمة المُسلَّم', 'الأجور'],
      [
        for (final x in rows)
          [
            x.read<String>('name'),
            x.read<int>('assigned'),
            x.read<int>('delivered'),
            Money(x.read<int>('revenue')),
            Money(x.read<int>('wages')),
          ],
      ],
    );
  }
}
