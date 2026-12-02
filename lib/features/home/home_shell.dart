import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/permissions.dart';
import '../../core/theme/app_theme.dart';
import '../../data/providers.dart';
import '../../data/providers_domain.dart';
import '../customers/customers_screen.dart';
import '../more/more_screen.dart';
import '../orders/order_status.dart';
import '../orders/orders_screen.dart';
import '../settings/settings_screen.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = <_Tab>[
      const _Tab('الرئيسية', Icons.home_outlined, Icons.home, _HomePage()),
      const _Tab('الطلبات', Icons.receipt_long_outlined, Icons.receipt_long, OrdersScreen()),
      const _Tab('الزبائن', Icons.people_outline, Icons.people, CustomersScreen()),
      const _Tab('المزيد', Icons.apps_outlined, Icons.apps, MoreScreen()),
      const _Tab('الإعدادات', Icons.settings_outlined, Icons.settings, SettingsScreen()),
    ];
    final i = _index.clamp(0, pages.length - 1);
    return Scaffold(
      appBar: AppBar(title: Text(pages[i].label)),
      body: pages[i].page,
      bottomNavigationBar: NavigationBar(
        selectedIndex: i,
        onDestinationSelected: (v) => setState(() => _index = v),
        destinations: [
          for (final t in pages)
            NavigationDestination(
                icon: Icon(t.icon), selectedIcon: Icon(t.selectedIcon), label: t.label),
        ],
      ),
    );
  }
}

class _Tab {
  const _Tab(this.label, this.icon, this.selectedIcon, this.page);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget page;
}

class _HomePage extends ConsumerWidget {
  const _HomePage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final user = session.user;
    final shops = ref.watch(shopsProvider).valueOrNull ?? const [];
    final shop = ref.watch(currentShopProvider);
    final seed = ref.watch(accentSeedProvider);
    final active = ref.watch(activeOrdersProvider).valueOrNull ?? const [];
    final today = dateOnly(DateTime.now());
    final finance = canManageFinance(user);
    final month = finance ? ref.watch(monthSummaryProvider).valueOrNull : null;
    final cs = Theme.of(context).colorScheme;

    final lateCount = active.where((o) => OrderStatus.isLate(o.order)).length;
    final ready = active.where((o) => o.order.status == OrderStatus.ready).length;
    final dueToday = active.where((o) {
      final d = o.order.dueDate;
      return d != null && dateOnly(d) == today;
    }).length;
    final upcoming = active.where((o) => o.order.dueDate != null).toList()
      ..sort((a, b) => a.order.dueDate!.compareTo(b.order.dueDate!));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        _Hero(
          name: user?.fullName ?? '',
          shopName: shop?.name ?? 'التقرير الموحد للمحلين',
          detail: shop == null
              ? 'اختر محلاً لعرض بياناته وإضافة الطلبات'
              : [shop.phone, shop.address]
                  .whereType<String>()
                  .where((e) => e.isNotEmpty)
                  .join('  •  '),
          seed: seed,
        ),
        const SizedBox(height: 14),
        if (session.isAdmin && shops.length == 2)
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              const ButtonSegment(value: 0, label: Text('الإجمالي')),
              for (final s in shops)
                ButtonSegment(
                    value: s.id,
                    label: Text(s.type == ShopTypes.men ? 'الرجالي' : 'العبايات')),
            ],
            selected: {session.shopId ?? 0},
            onSelectionChanged: (v) => ref
                .read(sessionProvider.notifier)
                .selectShop(v.first == 0 ? null : v.first),
          ),
        const SizedBox(height: 14),
        Row(
          children: [
            if (canTakePayments(user))
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => context.push('/orders/new'),
                  icon: const Icon(Icons.add),
                  label: const Text('طلب جديد'),
                ),
              ),
            if (finance) ...[
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => context.push('/debts'),
                  icon: const Icon(Icons.account_balance_wallet_outlined),
                  label: const Text('الديون'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => context.push('/accounts'),
                  icon: const Icon(Icons.bar_chart_outlined),
                  label: const Text('الحسابات'),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 14),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          childAspectRatio: 1.75,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          children: [
            _StatCard('طلبات جارية', '${active.length}', Icons.pending_actions),
            _StatCard('جاهزة للتسليم', '$ready', Icons.check_circle_outline),
            _StatCard('تسليم اليوم', '$dueToday', Icons.today),
            _StatCard('متأخرة', '$lateCount', Icons.warning_amber_rounded,
                alert: lateCount > 0),
            if (month != null) ...[
              _StatCard('محصّل هذا الشهر', formatMoney(month.collected), Icons.payments_outlined),
              _StatCard('الديون المتبقية', formatMoney(month.outstandingDebts),
                  Icons.account_balance_wallet_outlined),
              _StatCard('مصروفات الشهر', formatMoney(month.operatingExpenses), Icons.receipt_outlined),
              _StatCard('صافي الربح التقديري', formatMoney(month.netProfit), Icons.trending_up),
            ],
          ],
        ),
        const SizedBox(height: 18),
        Text('أقرب التسليمات', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        if (upcoming.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: Text('لا توجد طلبات جارية',
                    style: TextStyle(color: cs.onSurfaceVariant)),
              ),
            ),
          ),
        for (final o in upcoming.take(5))
          Card(
            child: ListTile(
              onTap: () => context.push('/orders/${o.order.id}'),
              leading: CircleAvatar(
                backgroundColor: OrderStatus.isLate(o.order)
                    ? AppColors.warning.withValues(alpha: 0.15)
                    : cs.secondaryContainer,
                foregroundColor:
                    OrderStatus.isLate(o.order) ? AppColors.warning : cs.onSecondaryContainer,
                child: Text('${o.order.dueDate!.day}',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              title: Text('${o.customer.name} • ${o.order.orderNo}'),
              subtitle: Text([
                fmtDate(o.order.dueDate!),
                if (o.order.garmentType != null) o.order.garmentType!,
                if (OrderStatus.isLate(o.order)) 'متأخر',
              ].join(' • ')),
              trailing: StatusChip(o.order.status),
            ),
          ),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.name,
    required this.shopName,
    required this.detail,
    required this.seed,
  });
  final String name;
  final String shopName;
  final String detail;
  final Color seed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Brand.burgundyDeep, seed],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: seed.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Brand.gold, width: 2),
            ),
            child: ClipOval(
              child: Image.asset('assets/brand/mt_logo.png', fit: BoxFit.cover),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('أهلاً بك',
                    style: TextStyle(color: Brand.goldSoft, fontSize: 13)),
                Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 21, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(shopName,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500)),
                if (detail.isNotEmpty)
                  Text(detail,
                      style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 11.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard(this.label, this.value, this.icon, {this.alert = false});
  final String label;
  final String value;
  final IconData icon;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = alert ? AppColors.warning : cs.primary;
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: alert ? AppColors.warning : cs.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(value,
                        style: TextStyle(
                            fontSize: 24, fontWeight: FontWeight.w700, color: color)),
                  ),
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
