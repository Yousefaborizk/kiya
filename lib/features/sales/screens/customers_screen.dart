import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/access/app_access.dart';
import '../../../core/theme/app_theme.dart';
import '../../../providers/current_role_provider.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/shared/app_bar_actions.dart';
import '../../../widgets/shared/app_shell.dart';
import '../../../widgets/shared/paged_list_view.dart';
import '../models/customer_model.dart';
import '../providers/sales_provider.dart';

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});

  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  final _searchController = TextEditingController();
  bool _showSearch = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canAdd = ref.watch(canProvider(AppAction.editCustomers));
    final customersAsync = ref.watch(customersListProvider);
    final theme = Theme.of(context);

    return AppShell(
      currentRoute: '/sales/customers',
      child: Scaffold(
        appBar: AppBar(
          title: _showSearch
              ? TextField(
                  controller: _searchController,
                  autofocus: true,
                  style: TextStyle(color: theme.colorScheme.onSurface),
                  decoration: InputDecoration(
                    hintText: 'search_customer_hint'.tr(),
                    hintStyle: TextStyle(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                    ),
                    border: InputBorder.none,
                  ),
                  onChanged: (value) {
                    ref.read(customerFilterProvider.notifier).state = ref
                        .read(customerFilterProvider)
                        .copyWith(search: value);
                  },
                )
              : Text('customers'.tr()),
          automaticallyImplyLeading: false,
          leading: pageLeading(context),
          actions: [
            IconButton(
              icon: Icon(_showSearch ? Icons.close : Icons.search),
              tooltip: 'search'.tr(),
              onPressed: () {
                setState(() {
                  _showSearch = !_showSearch;
                  if (!_showSearch) {
                    _searchController.clear();
                    ref.read(customerFilterProvider.notifier).state =
                        ref.read(customerFilterProvider).copyWith(search: '');
                  }
                });
              },
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'refresh'.tr(),
              onPressed: () => ref.invalidate(customersListProvider),
            ),
            const AppBarActions(),
          ],
        ),
        floatingActionButton: !canAdd ? null : FloatingActionButton.extended(
          onPressed: () => context.push('/sales/customers/new'),
          icon: const Icon(Icons.person_add),
          label: Text('add_customer'.tr()),
        ),
        body: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(customersListProvider);
          },
          child: customersAsync.when(
            data: (customers) {
              if (customers.isEmpty) {
                return EmptyStateWidget(
                  icon: Icons.people_outline,
                  title: 'no_customers'.tr(),
                  subtitle: 'no_customers_subtitle'.tr(),
                  actionLabel: canAdd ? 'add_customer'.tr() : null,
                  onAction: () => context.push('/sales/customers/new'),
                );
              }
              return PagedListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
                hasMore: ref.read(customersListProvider.notifier).hasMore,
                onLoadMore: ref.read(customersListProvider.notifier).loadMore,
                itemCount: customers.length,
                itemBuilder: (context, index) {
                  final customer = customers[index];
                  return _CustomerCard(
                    customer: customer,
                    onTap: () =>
                        context.push('/sales/customers/${customer.id}'),
                  );
                },
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline,
                    size: 48,
                    color: AppColors.error,
                  ),
                  const SizedBox(height: 12),
                  Text('error_label'.tr(args: [e.toString()])),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: () => ref.invalidate(customersListProvider),
                    child: Text('retry'.tr()),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CustomerCard extends StatelessWidget {
  final CustomerModel customer;
  final VoidCallback onTap;

  const _CustomerCard({required this.customer, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    String? primaryPhone;
    if (customer.phones.isNotEmpty) {
      final primary = customer.phones.firstWhere(
        (p) => p.isPrimary,
        orElse: () => customer.phones.first,
      );
      if (primary.number.isNotEmpty) primaryPhone = primary.number;
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: isDark
                    ? Colors.white.withValues(alpha: 0.1)
                    : AppColors.primary.withValues(alpha: 0.1),
                child: Text(
                  customer.name.isNotEmpty
                      ? customer.name[0].toUpperCase()
                      : '?',
                  style: TextStyle(
                    color: isDark ? Colors.white : AppColors.primary,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            customer.name,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        _TypeBadge(type: customer.customerType),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      customer.customerCode ?? '-',
                      style: TextStyle(
                        fontSize: 12,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                      ),
                    ),
                    if (primaryPhone != null) ...[
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(
                            Icons.phone,
                            size: 12,
                            color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            primaryPhone,
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (customer.rating > 0) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: List.generate(
                          5,
                          (i) => Icon(
                            i < customer.rating
                                ? Icons.star
                                : Icons.star_border,
                            color: AppColors.secondary,
                            size: 14,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TypeBadge extends StatelessWidget {
  final String type;
  const _TypeBadge({required this.type});

  Color get _color {
    switch (type) {
      case 'company':
        return AppColors.info;
      case 'distributor':
        return AppColors.secondary;
      case 'agent':
        return AppColors.warning;
      case 'government':
        return AppColors.primary;
      default:
        return AppColors.textSecondaryLight;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: _color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        'type_$type'.tr(),
        style: TextStyle(
          color: _color,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}