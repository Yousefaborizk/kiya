import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../providers/auth_provider.dart';

double _num(Object? v) => (v as num?)?.toDouble() ?? 0;

class DashboardMonth {
  /// First day of the month.
  final DateTime month;

  /// Invoice totals. Revenue and expenses come from the accounts instead and
  /// are null for a role that may not read them.
  final double sales;
  final double? revenue;
  final double? expenses;

  const DashboardMonth(this.month, this.sales, this.revenue, this.expenses);
}

class RankedItem {
  final String id;
  final String name;
  final double total;
  const RankedItem(this.id, this.name, this.total);
}

class DashboardData {
  final Map<String, dynamic> _json;
  const DashboardData(this._json);

  bool get showsFinance => _json['finance'] == true;
  double get salesMonth => _num(_json['sales_month']);
  double get salesPrevious => _num(_json['sales_previous']);
  double get collectedMonth => _num(_json['collected_month']);
  double get receivables => _num(_json['receivables']);
  double get overdue => _num(_json['overdue']);
  int count(String key) => _num(_json[key]).toInt();

  /// Change against the same days of last month; null with nothing to compare.
  double? get salesChange =>
      salesPrevious <= 0 ? null : (salesMonth - salesPrevious) / salesPrevious;

  List<DashboardMonth> get months => [
        for (final m in _json['monthly'] as List? ?? const [])
          DashboardMonth(
            DateTime.parse('${m['month']}-01'),
            _num(m['sales']),
            (m['revenue'] as num?)?.toDouble(),
            (m['expenses'] as num?)?.toDouble(),
          ),
      ];

  double get profitMonth {
    final last = months.lastOrNull;
    return (last?.revenue ?? 0) - (last?.expenses ?? 0);
  }

  List<RankedItem> topProducts(String lang) => [
        for (final p in _json['top_products'] as List? ?? const [])
          RankedItem(p['id'] as String,
              (p['name_$lang'] ?? p['name']) as String, _num(p['total'])),
      ];

  List<RankedItem> get topCustomers => [
        for (final c in _json['top_customers'] as List? ?? const [])
          RankedItem(c['id'] as String, c['name'] as String, _num(c['total'])),
      ];

  List<Map<String, dynamic>> get recentInvoices =>
      (_json['recent_invoices'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
}

final dashboardMonthsProvider = StateProvider<int>((ref) => 6);

final dashboardProvider =
    FutureProvider.autoDispose<DashboardData>((ref) async {
  ref.watch(currentUserIdProvider);
  final months = ref.watch(dashboardMonthsProvider);
  final data = await Supabase.instance.client
      .rpc('get_dashboard_overview', params: {'p_months': months});
  return DashboardData(data as Map<String, dynamic>);
});
