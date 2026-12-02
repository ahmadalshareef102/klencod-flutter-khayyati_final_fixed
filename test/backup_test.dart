import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khayyati/core/constants.dart';
import 'package:khayyati/core/security/password_hasher.dart';
import 'package:khayyati/core/xlsx_writer.dart';
import 'package:khayyati/core/zip_util.dart';
import 'package:khayyati/data/db/app_database.dart';
import 'package:khayyati/features/auth/auth_repository.dart';
import 'package:khayyati/features/backup/backup_service.dart';
import 'package:khayyati/features/customers/customer_repository.dart';

void main() {
  late Directory root;
  late File dbFile;
  late AppDatabase db;
  late BackupService svc;
  late int admin;

  BackupService serviceFor(AppDatabase d, Directory r) => BackupService(d,
      mediaRoot: Directory('${r.path}/docs'),
      tempDir: Directory('${r.path}/tmp'),
      backupsDir: Directory('${r.path}/docs/backups'));

  setUp(() async {
    root = Directory.systemTemp.createTempSync('khayyati_bk_');
    Directory('${root.path}/docs/order_images').createSync(recursive: true);
    File('${root.path}/docs/order_images/a.jpg').writeAsBytesSync([1, 2, 3, 4]);
    dbFile = File('${root.path}/docs/khayyati.sqlite');
    db = AppDatabase(NativeDatabase(dbFile));
    admin = (await AuthRepository(db, hasher: PasswordHasher(iterations: 1000))
            .createAdmin(fullName: 'المدير', username: 'admin', password: 'password123'))
        .id;
    await CustomerRepository(db)
        .create(actorId: admin, shopId: 1, name: 'زبون النسخ', phone: '0501111111');
    svc = serviceFor(db, root);
  });

  tearDown(() async {
    try {
      await db.close();
    } catch (_) {}
    root.deleteSync(recursive: true);
  });

  test('النسخة سليمة وتحتوي القاعدة والصور والمانيفست', () async {
    final bytes = await svc.createBackup();
    final names = unzipStore(bytes).map((e) => e.name).toList();
    expect(names, containsAll(['manifest.json', 'khayyati.sqlite', 'media/order_images/a.jpg']));
    final check = await svc.verify(bytes);
    expect(check.ok, isTrue, reason: check.error);
    expect((check.manifest!['counts'] as Map)['customers'], 1);
  });

  test('رفض الملفات التالفة والناقصة', () async {
    final bytes = await svc.createBackup();

    expect((await svc.verify(Uint8List.fromList([1, 2, 3]))).ok, isFalse);
    expect((await svc.verify(bytes.sublist(0, bytes.length ~/ 2))).ok, isFalse);

    // تلاعب بالصورة مع إبقاء البيان كما هو → فشل التجزئة
    final entries = unzipStore(bytes).map((e) {
      if (e.name == 'media/order_images/a.jpg') return ZipEntry(e.name, Uint8List.fromList([9, 9]));
      return e;
    }).toList();
    final tampered = zipStore(entries);
    final r1 = await svc.verify(tampered);
    expect(r1.ok, isFalse);
    expect(r1.error, contains('تالف'));

    // حذف ملف مذكور في البيان → نسخة ناقصة
    final missing = zipStore(unzipStore(bytes).where((e) => e.name != 'media/order_images/a.jpg').toList());
    final r2 = await svc.verify(missing);
    expect(r2.ok, isFalse);
    expect(r2.error, contains('ناقصة'));

    // ملف ZIP صحيح لكنه ليس نسخة خياطتي
    final other = zipStore([ZipEntry('x.txt', Uint8List.fromList(utf8.encode('hi')))]);
    expect((await svc.verify(other)).ok, isFalse);
  });

  test('الاستعادة: نسخة أمان أولاً ثم استبدال القاعدة والصور', () async {
    final bytes = await svc.createBackup();

    // هاتف آخر: قاعدة جديدة فارغة وصورة مختلفة
    final other = Directory.systemTemp.createTempSync('khayyati_bk2_');
    addTearDown(() => other.deleteSync(recursive: true));
    Directory('${other.path}/docs/order_images').createSync(recursive: true);
    File('${other.path}/docs/order_images/old.jpg').writeAsBytesSync([7]);
    final file2 = File('${other.path}/docs/khayyati.sqlite');
    final db2 = AppDatabase(NativeDatabase(file2));
    final admin2 = (await AuthRepository(db2, hasher: PasswordHasher(iterations: 1000))
            .createAdmin(fullName: 'مدير آخر', username: 'other', password: 'password123'))
        .id;
    final svc2 = serviceFor(db2, other);

    final safety = await svc2.restore(admin2, bytes);
    expect(safety.name, startsWith('before-restore-'));
    expect(safety.file.existsSync(), isTrue);

    expect(File('${other.path}/docs/order_images/a.jpg').readAsBytesSync(), [1, 2, 3, 4]);
    expect(File('${other.path}/docs/order_images/old.jpg').existsSync(), isFalse);

    final reopened = AppDatabase(NativeDatabase(file2));
    addTearDown(reopened.close);
    final customers = await reopened.select(reopened.customers).get();
    expect(customers.single.name, 'زبون النسخ');
    final users = await reopened.select(reopened.users).get();
    expect(users.map((u) => u.username), ['admin']);
  });

  test('الاستعادة والنسخ للمدير فقط', () async {
    final worker = (await AuthRepository(db, hasher: PasswordHasher(iterations: 1000)).createWorker(
            actorId: admin,
            fullName: 'عامل',
            username: 'worker1',
            password: 'workerpass1',
            shopId: 1))
        .id;
    await expectLater(svc.createAndStore(worker), throwsA(isA<AppException>()));
    final bytes = await svc.createBackup();
    await expectLater(svc.restore(worker, bytes), throwsA(isA<AppException>()));
  });

  test('ZIP وXLSX: بنية صحيحة وتجزئة CRC', () {
    expect(crc32(utf8.encode('123456789')), 0xCBF43926);
    final xlsx = buildXlsx([
      const XlsxSheet('ملخص', [
        ['البند', 'القيمة'],
        ['الإيراد', 1250.5],
      ]),
    ]);
    final files = {for (final e in unzipStore(xlsx)) e.name: utf8.decode(e.data)};
    expect(files.keys, containsAll(['[Content_Types].xml', 'xl/workbook.xml', 'xl/worksheets/sheet1.xml']));
    expect(files['xl/workbook.xml'], contains('ملخص'));
    expect(files['xl/worksheets/sheet1.xml'], contains('rightToLeft="1"'));
    expect(files['xl/worksheets/sheet1.xml'], contains('<v>1250.5</v>'));
  });
}
