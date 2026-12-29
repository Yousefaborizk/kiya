import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/utils/formatters.dart';

class ExpenseModel {
  final String id;
  final DateTime date;
  final String description;
  final double amount;
  final String accountId;
  final String? accountName;
  final String paymentMethod;
  final String? reference;
  final String? notes;
  final String? branchId;

  const ExpenseModel({
    required this.id,
    required this.date,
    required this.description,
    required this.amount,
    required this.accountId,
    this.accountName,
    this.paymentMethod = 'cash',
    this.reference,
    this.notes,
    this.branchId,
  });

  factory ExpenseModel.fromJson(Map<String, dynamic> json) => ExpenseModel(
        id: json['id'] as String,
        date: DateTime.parse(json['expense_date'] as String),
        description: json['description'] as String,
        amount: (json['amount'] as num).toDouble(),
        accountId: json['account_id'] as String,
        accountName:
            (json['accounts'] as Map<String, dynamic>?)?['name'] as String?,
        paymentMethod: json['payment_method'] as String? ?? 'cash',
        reference: json['reference'] as String?,
        notes: json['notes'] as String?,
        branchId: json['branch_id'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'expense_date': formatDate(date),
        'description': description,
        'amount': amount,
        'account_id': accountId,
        'payment_method': paymentMethod,
        'reference': reference,
        'notes': notes,
        'branch_id': branchId,
      };
}

class PaymentRecord {
  final String id;
  final String invoiceId;
  final String? invoiceNumber;
  final String? customerName;
  final double amount;
  final DateTime date;
  final String? method;
  final String? reference;

  const PaymentRecord({
    required this.id,
    required this.invoiceId,
    this.invoiceNumber,
    this.customerName,
    required this.amount,
    required this.date,
    this.method,
    this.reference,
  });

  factory PaymentRecord.fromJson(Map<String, dynamic> json) {
    final invoice = json['invoices'] as Map<String, dynamic>?;
    return PaymentRecord(
      id: json['id'] as String,
      invoiceId: json['invoice_id'] as String,
      invoiceNumber: invoice?['invoice_number'] as String?,
      customerName:
          (invoice?['customers'] as Map<String, dynamic>?)?['name'] as String?,
      amount: (json['amount'] as num).toDouble(),
      date: DateTime.parse(json['payment_date'] as String),
      method: json['payment_method'] as String?,
      reference: json['reference'] as String?,
    );
  }
}

/// Payments and expenses share the same three filters.
class MoneyFilter {
  final String? method;
  final String? accountId;
  final DateTime? from;
  final DateTime? to;

  const MoneyFilter({this.method, this.accountId, this.from, this.to});

  bool get isEmpty =>
      method == null && accountId == null && from == null && to == null;

  MoneyFilter withMethod(String? v) =>
      MoneyFilter(method: v, accountId: accountId, from: from, to: to);
  MoneyFilter withAccount(String? v) =>
      MoneyFilter(method: method, accountId: v, from: from, to: to);
  MoneyFilter withDates(DateTime? from, DateTime? to) =>
      MoneyFilter(method: method, accountId: accountId, from: from, to: to);
}

class FinanceService {
  final SupabaseClient _client = Supabase.instance.client;

  Future<List<PaymentRecord>> getPayments(
    MoneyFilter filter,
    int from,
    int to,
  ) async {
    var query = _client
        .from('payments')
        .select('*, invoices(invoice_number, customers(name))');
    if (filter.method != null) {
      query = query.eq('payment_method', filter.method!);
    }
    if (filter.from != null) {
      query = query.gte('payment_date', formatDate(filter.from!));
    }
    if (filter.to != null) {
      query = query.lte('payment_date', formatDate(filter.to!));
    }
    final data = await query
        .order('payment_date', ascending: false)
        .order('created_at', ascending: false)
        .order('id')
        .range(from, to);
    return data.map(PaymentRecord.fromJson).toList();
  }

  Future<List<ExpenseModel>> getExpenses(
    MoneyFilter filter,
    int from,
    int to,
  ) async {
    var query = _client.from('expenses').select('*, accounts(name)');
    if (filter.method != null) {
      query = query.eq('payment_method', filter.method!);
    }
    if (filter.accountId != null) {
      query = query.eq('account_id', filter.accountId!);
    }
    if (filter.from != null) {
      query = query.gte('expense_date', formatDate(filter.from!));
    }
    if (filter.to != null) {
      query = query.lte('expense_date', formatDate(filter.to!));
    }
    final data = await query
        .order('expense_date', ascending: false)
        .order('created_at', ascending: false)
        .order('id')
        .range(from, to);
    return data.map(ExpenseModel.fromJson).toList();
  }

  Future<ExpenseModel?> getExpense(String id) async {
    final data = await _client
        .from('expenses')
        .select('*, accounts(name)')
        .eq('id', id)
        .maybeSingle();
    return data == null ? null : ExpenseModel.fromJson(data);
  }

  /// The database writes the matching journal entry in the same step.
  Future<void> saveExpense(ExpenseModel expense) => expense.id.isEmpty
      ? _client.rpc('create_expense_with_journal',
          params: {'p_expense': expense.toJson()})
      : _client.rpc('update_expense_with_journal',
          params: {'p_expense_id': expense.id, 'p_expense': expense.toJson()});

  Future<void> deleteExpense(String id) =>
      _client.rpc('delete_expense', params: {'p_expense_id': id});
}
