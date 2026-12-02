import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/dates.dart';
import '../../core/permissions.dart';
import '../../core/ui.dart';
import '../../data/providers.dart';
import '../../data/providers_domain.dart';
import 'backup_service.dart';

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  List<StoredBackup> _list = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<BackupService> _svc() => ref.read(backupServiceProvider.future);

  Future<void> _refresh() async {
    final l = await (await _svc()).listStored();
    if (mounted) setState(() => _list = l);
  }

  int get _actor => ref.read(sessionProvider).user!.id;

  Future<void> _create() async {
    setState(() => _busy = true);
    final ok = await guard(context, () async {
      await (await _svc()).createAndStore(_actor);
    });
    await _refresh();
    if (mounted) {
      setState(() => _busy = false);
      if (ok) showMsg(context, 'تم إنشاء النسخة الاحتياطية');
    }
  }

  Future<void> _share(StoredBackup b) async {
    await Share.shareXFiles([XFile(b.file.path)], subject: b.name);
  }

  Future<void> _saveAs(StoredBackup b) async {
    final bytes = await b.file.readAsBytes();
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'حفظ النسخة الاحتياطية',
      fileName: b.name,
      bytes: bytes,
    );
    if (path != null && mounted) showMsg(context, 'تم حفظ الملف');
  }

  Future<void> _pickAndRestore() async {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final bytes = r?.files.single.bytes;
    if (bytes == null) return;
    await _restore(bytes);
  }

  Future<void> _restore(Uint8List bytes) async {
    final svc = await _svc();
    final check = await svc.verify(bytes);
    if (!mounted) return;
    if (!check.ok) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('نسخة غير صالحة'),
          content: Text(check.error ?? 'تعذّر التحقق من الملف'),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('حسناً'))],
        ),
      );
      return;
    }
    final m = check.manifest!;
    final counts = (m['counts'] as Map?) ?? const {};
    final created = DateTime.tryParse('${m['createdAt']}');
    final go = await confirmDialog(
      context,
      'استعادة النسخة؟',
      'تاريخ النسخة: ${created == null ? '-' : fmtDateTime(created)}\n'
          'الزبائن: ${counts['customers'] ?? 0} • الطلبات: ${counts['orders'] ?? 0} • الدفعات: ${counts['payments'] ?? 0}\n\n'
          'ستُستبدل كل البيانات الحالية بهذه النسخة. تُنشأ نسخة احتياطية من بياناتك الحالية تلقائياً قبل الاستعادة، ثم تُسجَّل خروجك.',
      ok: 'استعادة',
    );
    if (!go || !mounted) return;
    setState(() => _busy = true);
    try {
      await svc.restore(_actor, bytes);
      ref.invalidate(databaseProvider);
      ref.invalidate(adminExistsProvider);
      ref.read(sessionProvider.notifier).logout();
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showMsg(context, e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).user;
    if (!isAdmin(user)) {
      return Scaffold(
          appBar: AppBar(title: const Text('النسخ الاحتياطي')),
          body: const Center(child: Text('هذا القسم للمدير فقط')));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('النسخ الاحتياطي')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('نسخة كاملة', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 6),
                  const Text(
                      'تشمل قاعدة البيانات كاملة (الزبائن، المقاسات، الطلبات، الدفعات، المخزون، '
                      'المصروفات، المستخدمون، الإعدادات) وكل الصور والرسوم والشعارات. '
                      'الملف مناسب للنقل إلى هاتف آخر.'),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : _create,
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.backup_outlined),
                    label: const Text('إنشاء نسخة احتياطية الآن'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _pickAndRestore,
                    icon: const Icon(Icons.restore),
                    label: const Text('استعادة من ملف'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text('النسخ المحفوظة على هذا الجهاز', style: Theme.of(context).textTheme.titleSmall),
          if (_list.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('لا توجد نسخ بعد'))),
          for (final b in _list)
            Card(
              child: ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: Text(b.name, style: const TextStyle(fontSize: 14)),
                subtitle: Text(
                    '${fmtDateTime(b.file.lastModifiedSync())} • ${(b.size / 1024 / 1024).toStringAsFixed(2)} م.ب'),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) async {
                    switch (v) {
                      case 'share':
                        await _share(b);
                      case 'save':
                        await _saveAs(b);
                      case 'restore':
                        await _restore(await b.file.readAsBytes());
                      case 'delete':
                        final ok = await confirmDialog(
                            context, 'حذف النسخة', 'يُحذف الملف من هذا الجهاز فقط. متابعة؟');
                        if (ok) {
                          await b.file.delete();
                          await _refresh();
                        }
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'share', child: Text('مشاركة')),
                    PopupMenuItem(value: 'save', child: Text('حفظ في مكان تختاره')),
                    PopupMenuItem(value: 'restore', child: Text('استعادة هذه النسخة')),
                    PopupMenuItem(value: 'delete', child: Text('حذف الملف')),
                  ],
                ),
              ),
            ),
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
                'نصيحة: بعد كل أسبوع أنشئ نسخة وشاركها إلى واتساب أو Drive أو احفظها في ذاكرة الهاتف، '
                'فالنسخ الداخلية تُحذف إن حذفت التطبيق.',
                style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
