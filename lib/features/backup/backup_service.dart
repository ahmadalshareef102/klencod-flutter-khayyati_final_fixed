import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';

import '../../core/constants.dart';
import '../../core/permissions.dart';
import '../../core/zip_util.dart';
import '../../data/db/app_database.dart';

class BackupCheck {
  const BackupCheck.ok(this.manifest)
      : ok = true,
        error = null;
  const BackupCheck.fail(this.error)
      : ok = false,
        manifest = null;
  final bool ok;
  final String? error;
  final Map<String, dynamic>? manifest;
}

class StoredBackup {
  const StoredBackup(this.file, this.name, this.size);
  final File file;
  final String name;
  final int size;
}

/// نسخ احتياطي واستعادة حقيقيان: قاعدة البيانات + الصور + مانيفست بتجزئة SHA-256.
/// الملف ZIP بامتداد .ktb يمكن نقله إلى هاتف آخر واستعادته من هناك.
class BackupService {
  BackupService(this.db, {required this.mediaRoot, required this.tempDir, required this.backupsDir});

  final AppDatabase db;

  /// مجلد يحتوي مجلدات الصور (order_images, sketches, logos).
  final Directory mediaRoot;
  final Directory tempDir;
  final Directory backupsDir;

  static const magic = 'khayyati-backup';
  static const formatVersion = 1;
  static const mediaFolders = ['order_images', 'sketches', 'logos'];
  static const dbEntry = 'khayyati.sqlite';

  static String _stamp(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}${two(d.month)}${two(d.day)}-${two(d.hour)}${two(d.minute)}${two(d.second)}';
  }

  static String sha(List<int> data) => sha256.convert(data).toString();

  Future<int> _count(String table) async {
    final r = await db.customSelect('SELECT COUNT(*) AS c FROM $table').getSingle();
    return r.read<int>('c');
  }

  /// يبني النسخة الاحتياطية في الذاكرة. VACUUM INTO يعطي نسخة متسقة من القاعدة.
  Future<Uint8List> createBackup() async {
    await tempDir.create(recursive: true);
    final copy = File('${tempDir.path}/bk_${DateTime.now().microsecondsSinceEpoch}.sqlite');
    if (await copy.exists()) await copy.delete();
    await db.customStatement("VACUUM INTO '${copy.path.replaceAll("'", "''")}'");
    final dbBytes = await copy.readAsBytes();
    await copy.delete();

    final entries = <ZipEntry>[ZipEntry(dbEntry, dbBytes)];
    for (final folder in mediaFolders) {
      final dir = Directory('${mediaRoot.path}/$folder');
      if (!await dir.exists()) continue;
      await for (final f in dir.list()) {
        if (f is! File) continue;
        final name = f.uri.pathSegments.last;
        entries.add(ZipEntry('media/$folder/$name', await f.readAsBytes()));
      }
    }

    final manifest = {
      'magic': magic,
      'formatVersion': formatVersion,
      'schemaVersion': db.schemaVersion,
      'createdAt': DateTime.now().toIso8601String(),
      'counts': {
        'customers': await _count('customers'),
        'orders': await _count('orders'),
        'payments': await _count('payments'),
        'expenses': await _count('expenses'),
        'fabrics': await _count('fabrics'),
        'users': await _count('users'),
      },
      'files': [
        for (final e in entries) {'name': e.name, 'size': e.data.length, 'sha256': sha(e.data)},
      ],
    };
    return zipStore([
      ZipEntry('manifest.json', Uint8List.fromList(utf8.encode(jsonEncode(manifest)))),
      ...entries,
    ]);
  }

  /// ينشئ النسخة ويحفظها في مجلد النسخ الداخلي ويسجّلها في backups_log.
  Future<StoredBackup> createAndStore(int actorId, {String prefix = 'khayyati-backup'}) async {
    await requireAdmin(db, actorId);
    final bytes = await createBackup();
    await backupsDir.create(recursive: true);
    final name = '$prefix-${_stamp(DateTime.now())}.ktb';
    final file = File('${backupsDir.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    await db.into(db.backupsLog).insert(BackupsLogCompanion.insert(
          path: file.path,
          sizeBytes: Value(bytes.length),
          checksum: Value(sha(bytes)),
        ));
    await db.audit(userId: actorId, action: 'create_backup', entity: 'backup', details: name);
    await _pruneOld(keep: 15);
    return StoredBackup(file, name, bytes.length);
  }

  Future<void> _pruneOld({required int keep}) async {
    if (!await backupsDir.exists()) return;
    final files = <File>[
      await for (final f in backupsDir.list())
        if (f is File && f.path.endsWith('.ktb')) f,
    ];
    if (files.length <= keep) return;
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    for (final f in files.skip(keep)) {
      try {
        await f.delete();
      } catch (_) {}
    }
  }

  Future<List<StoredBackup>> listStored() async {
    if (!await backupsDir.exists()) return [];
    final files = <File>[
      await for (final f in backupsDir.list())
        if (f is File && f.path.endsWith('.ktb')) f,
    ];
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return [for (final f in files) StoredBackup(f, f.uri.pathSegments.last, f.lengthSync())];
  }

  /// يتحقق من سلامة الملف قبل أي استعادة: بنية ZIP، المانيفست، تجزئات الملفات،
  /// ترويسة SQLite، سلامة القاعدة، ووجود الجداول الأساسية. لا تُقبل نسخة ناقصة.
  Future<BackupCheck> verify(Uint8List bytes) async {
    final List<ZipEntry> entries;
    try {
      entries = unzipStore(bytes);
    } on FormatException catch (e) {
      return BackupCheck.fail('الملف ليس نسخة احتياطية صالحة (${e.message})');
    }
    final byName = {for (final e in entries) e.name: e};
    final mf = byName['manifest.json'];
    if (mf == null) return const BackupCheck.fail('ملف النسخة لا يحتوي على بيان (manifest)');
    final Map<String, dynamic> manifest;
    try {
      manifest = jsonDecode(utf8.decode(mf.data)) as Map<String, dynamic>;
    } catch (_) {
      return const BackupCheck.fail('بيان النسخة تالف');
    }
    if (manifest['magic'] != magic) {
      return const BackupCheck.fail('هذا الملف ليس نسخة احتياطية لتطبيق خياطتي');
    }
    if ((manifest['formatVersion'] as int? ?? 0) > formatVersion) {
      return const BackupCheck.fail('النسخة من إصدار أحدث من التطبيق. حدّث التطبيق أولاً');
    }
    if ((manifest['schemaVersion'] as int? ?? 0) > db.schemaVersion) {
      return const BackupCheck.fail('قاعدة بيانات النسخة أحدث من هذا التطبيق. حدّث التطبيق أولاً');
    }
    final files = (manifest['files'] as List?) ?? const [];
    if (files.isEmpty || !files.any((f) => (f as Map)['name'] == dbEntry)) {
      return const BackupCheck.fail('النسخة ناقصة: لا تحتوي على قاعدة البيانات');
    }
    for (final f in files) {
      final m = f as Map<String, dynamic>;
      final e = byName[m['name']];
      if (e == null) return BackupCheck.fail('النسخة ناقصة: الملف ${m['name']} مفقود');
      if (e.data.length != m['size'] || sha(e.data) != m['sha256']) {
        return BackupCheck.fail('الملف ${m['name']} تالف (فشل التحقق من التجزئة)');
      }
    }

    final dbBytes = byName[dbEntry]!.data;
    if (dbBytes.length < 100 || ascii.decode(dbBytes.sublist(0, 15), allowInvalid: true) != 'SQLite format 3') {
      return const BackupCheck.fail('ملف قاعدة البيانات داخل النسخة غير صالح');
    }
    final userVersion = ByteData.sublistView(dbBytes).getUint32(60, Endian.big);
    if (userVersion > db.schemaVersion) {
      return const BackupCheck.fail('قاعدة بيانات النسخة أحدث من هذا التطبيق');
    }

    await tempDir.create(recursive: true);
    final probe = File('${tempDir.path}/probe_${DateTime.now().microsecondsSinceEpoch}.sqlite');
    await probe.writeAsBytes(dbBytes, flush: true);
    final tmp = AppDatabase(NativeDatabase(probe));
    try {
      final integrity = await tmp.customSelect('PRAGMA integrity_check').get();
      if (integrity.isEmpty || integrity.first.data.values.first != 'ok') {
        return const BackupCheck.fail('فشل فحص سلامة قاعدة البيانات في النسخة');
      }
      final tables = (await tmp.customSelect("SELECT name FROM sqlite_master WHERE type = 'table'").get())
          .map((r) => r.read<String>('name'))
          .toSet();
      const requiredTables = {
        'shops', 'users', 'customers', 'measurements', 'orders', 'order_measurements',
        'order_items', 'order_status_history', 'payments', 'expenses', 'fabrics',
        'inventory_transactions', 'suppliers', 'supplier_payments', 'order_costs',
        'settings', 'backups_log', 'audit_log',
      };
      final missing = requiredTables.difference(tables);
      if (missing.isNotEmpty) {
        return BackupCheck.fail('النسخة ناقصة: جداول مفقودة (${missing.join('، ')})');
      }
      final admins = await tmp.customSelect("SELECT COUNT(*) AS c FROM users WHERE role = 'admin'").getSingle();
      if (admins.read<int>('c') == 0) {
        return const BackupCheck.fail('النسخة لا تحتوي على حساب مدير');
      }
    } catch (_) {
      return const BackupCheck.fail('تعذّر قراءة قاعدة البيانات في النسخة');
    } finally {
      await tmp.close();
      try {
        await probe.delete();
      } catch (_) {}
    }
    return BackupCheck.ok(manifest);
  }

  Future<String> _dbPath() async {
    final rows = await db.customSelect('PRAGMA database_list').get();
    final main = rows.firstWhere((r) => r.read<String>('name') == 'main');
    return main.read<String>('file');
  }

  /// يستعيد النسخة. يُنشئ نسخة احتياطية من البيانات الحالية أولاً، ثم يغلق القاعدة
  /// ويستبدلها. **بعد النجاح يجب على المستدعي إعادة إنشاء مزوّد القاعدة وتسجيل الخروج.**
  Future<StoredBackup> restore(int actorId, Uint8List bytes) async {
    await requireAdmin(db, actorId);
    final check = await verify(bytes);
    if (!check.ok) throw AppException(check.error ?? 'نسخة غير صالحة');

    final safety = await createAndStore(actorId, prefix: 'before-restore');
    final entries = {for (final e in unzipStore(bytes)) e.name: e};
    final dbPath = await _dbPath();

    // الصور: استبدال المجلدات بما في النسخة
    for (final folder in mediaFolders) {
      final dir = Directory('${mediaRoot.path}/$folder');
      if (await dir.exists()) await dir.delete(recursive: true);
    }
    for (final e in entries.values) {
      if (!e.name.startsWith('media/')) continue;
      final f = File('${mediaRoot.path}/${e.name.substring(6)}');
      await f.parent.create(recursive: true);
      await f.writeAsBytes(e.data, flush: true);
    }

    await db.close();
    final staging = File('$dbPath.restoring');
    await staging.writeAsBytes(entries[dbEntry]!.data, flush: true);
    for (final suffix in ['-wal', '-shm', '-journal']) {
      final f = File('$dbPath$suffix');
      if (await f.exists()) await f.delete();
    }
    await staging.rename(dbPath);
    return safety;
  }
}
