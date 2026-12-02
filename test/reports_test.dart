import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khayyati/core/security/password_hasher.dart';
import 'package:khayyati/core/zip_util.dart';
import 'package:khayyati/data/db/app_database.dart';
import 'package:khayyati/features/auth/auth_repository.dart';
import 'package:khayyati/features/customers/customer_repository.dart';
import 'package:khayyati/features/expenses/expense_repository.dart';
import 'package:khayyati/features/invoices/invoice_pdf.dart';
import 'package:khayyati/features/orders/order_repository.dart';
import 'package:khayyati/features/orders/order_status.dart';
import 'package:khayyati/features/payments/payment_repository.dart';
import 'package:khayyati/features/reports/report_models.dart';
import 'package:khayyati/features/reports/report_service.dart';

Future<PdfFonts> _fonts() async {
  ByteData read(String p) => ByteData.sublistView(File(p).readAsBytesSync());
  return PdfFonts(read('assets/fonts/pdf/DejaVuSans.ttf'), read('assets/fonts/pdf/DejaVuSans-Bold.ttf'));
}

void main() {
  late AppDatabase db;
  late ReportService svc;
  late int admin;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    svc = ReportService(db, fontLoader: _fonts);
    admin = (await AuthRepository(db, hasher: PasswordHasher(iterations: 1000))
            .createAdmin(fullName: 'المدير', username: 'admin', password: 'password123'))
        .id;
    final cust = await CustomerRepository(db)
        .create(actorId: admin, shopId: 1, name: 'زبون', phone: '0500000001');
    final orders = OrderRepository(db);
    final id = await orders.create(
        admin,
        OrderInput(
            shopId: 1,
            customerId: cust,
            orderDate: DateTime.now(),
            dueDate: DateTime.now().add(const Duration(days: 3)),
            garmentType: 'ثوب',
            price: 100000,
            deposit: 30000));
    await PaymentRepository(db)
        .add(actorId: admin, orderId: id, amount: 20000, paidAt: DateTime.now());
    await orders.changeStatus(admin, id, OrderStatus.delivered, null);
    await ExpenseRepository(db).add(
        actorId: admin, shopId: 1, category: 'rent', amount: 5000, date: DateTime.now());
  });
  tearDown(() => db.close());

  ReportRequest req(String kind, {int? shop}) {
    final t = DateTime.now();
    final today = DateTime(t.year, t.month, t.day);
    return ReportRequest(
      kind: kind,
      from: kind == 'daily' ? today : DateTime(t.year, t.month, 1),
      to: kind == 'daily' ? today.add(const Duration(days: 1)) : DateTime(t.year, t.month + 1, 1),
      shopId: shop,
      scopeLabel: 'اختبار',
    );
  }

  test('التقرير اليومي: الجداول والملخص', () async {
    final d = await svc.data(admin, req('daily', shop: 1));
    expect(d.tables.map((t) => t.title),
        ['الطلبات الجديدة', 'التسليمات', 'المدفوعات', 'المصروفات', 'الديون المتبقية']);
    expect(d.tables[0].rows.length, 1);
    expect(d.tables[1].rows.length, 1);
    expect(d.tables[2].rows.length, 2);
    expect(d.tables[3].rows.length, 1);
    final debts = d.tables[4];
    expect((debts.footer!.last! as Money).minor, 50000);
    final collected = d.summary.firstWhere((e) => e.key.startsWith('المحصَّل')).value as Money;
    expect(collected.minor, 50000);
  });

  test('التقرير الشهري: العاملون والمخزون والفصل بين المحلين', () async {
    final d = await svc.data(admin, req('monthly', shop: 1));
    expect(d.tables.map((t) => t.title),
        containsAll(['أداء العاملين', 'المصروفات حسب الفئة', 'المخزون', 'الديون المتبقية']));
    final other = await svc.data(admin, req('monthly', shop: 2));
    expect(other.tables.firstWhere((t) => t.title == 'الديون المتبقية').rows, isEmpty);
    final all = await svc.data(admin, req('monthly'));
    expect(all.tables.firstWhere((t) => t.title == 'الديون المتبقية').rows.length, 1);
  });

  test('PDF وExcel يُولَّدان، والتقارير للصلاحيات المالية فقط', () async {
    final pdf = await svc.pdf(admin, req('daily', shop: 1));
    expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');
    final xlsx = await svc.xlsx(admin, req('monthly'));
    final names = unzipStore(xlsx).map((e) => e.name);
    expect(names, contains('xl/worksheets/sheet1.xml'));

    final worker = (await AuthRepository(db, hasher: PasswordHasher(iterations: 1000)).createWorker(
            actorId: admin,
            fullName: 'عامل',
            username: 'worker1',
            password: 'workerpass1',
            shopId: 1))
        .id;
    await expectLater(svc.data(worker, req('daily')), throwsA(anything));
  });
}
