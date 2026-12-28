import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/money.dart';
import '../categories/category_style_catalog.dart';

class SpaceSummary {
  const SpaceSummary({
    required this.balance,
    required this.receivableRemaining,
    required this.receivedTotal,
    required this.accountsCount,
    required this.agreementsCount,
    required this.overdueInstallments,
    this.bankToCheck = 0,
    this.receivableDueNext30DaysTotal,
    this.archivedAccountsCount = 0,
    this.payables = PayablesSummary.empty,
    this.categories = CategoriesSummary.empty,
    this.projection = const [],
    this.monthly = const [],
  });

  factory SpaceSummary.fromJson(Map<String, dynamic> json) => SpaceSummary(
    balance: Money.parse(json['balance'] as String),
    receivableRemaining: Money.parse(json['receivable_remaining'] as String),
    receivedTotal: Money.parse(json['received_total'] as String),
    receivableDueNext30DaysTotal:
        switch (json['receivable_due_next_30_days_total']) {
          final String value => Money.parse(value),
          _ => null,
        },
    accountsCount: json['accounts_count'] as int,
    agreementsCount: json['agreements_count'] as int,
    overdueInstallments: json['overdue_installments'] as int,
    bankToCheck: json['bank_to_check_count'] as int? ?? 0,
    archivedAccountsCount: json['archived_accounts_count'] as int? ?? 0,
    payables: json['payables'] == null
        ? PayablesSummary.empty
        : PayablesSummary.fromJson(json['payables'] as Map<String, dynamic>),
    categories: json['month_categories_summary'] == null
        ? CategoriesSummary.empty
        : CategoriesSummary.fromJson(
            json['month_categories_summary'] as Map<String, dynamic>,
          ),
    projection: [
      for (final item in json['projection'] as List? ?? const [])
        ProjectionPoint.fromJson(item as Map<String, dynamic>),
    ],
    monthly: [
      for (final item in json['monthly'] as List? ?? const [])
        MonthResult.fromJson(item as Map<String, dynamic>),
    ],
  );

  final Money balance;
  final Money receivableRemaining;
  final Money? receivableDueNext30DaysTotal;
  final Money receivedTotal;
  final int accountsCount;
  final int agreementsCount;
  final int overdueInstallments;

  /// Movimentos do banco esperando conferência.
  final int bankToCheck;

  /// Contas arquivadas: o saldo delas continua em [balance].
  final int archivedAccountsCount;

  /// A pagar: previsto e realizado, separados do saldo.
  final PayablesSummary payables;

  /// O que foi efetivado no mês atual, por categoria.
  final CategoriesSummary categories;

  /// Saldo previsto ao fim de cada dia, de hoje a hoje + 30.
  final List<ProjectionPoint> projection;

  /// Resultado dos últimos seis meses; o último é o atual.
  final List<MonthResult> monthly;
}

class ProjectionPoint {
  const ProjectionPoint({required this.date, required this.balance});

  factory ProjectionPoint.fromJson(Map<String, dynamic> json) =>
      ProjectionPoint(
        date: json['date'] as String,
        balance: Money.parse(json['balance'] as String),
      );

  final String date;
  final Money balance;
}

/// Entradas e saídas efetivadas em um mês, sem transferências internas.
class MonthResult {
  const MonthResult({
    required this.month,
    required this.inflow,
    required this.outflow,
    required this.net,
  });

  factory MonthResult.fromJson(Map<String, dynamic> json) => MonthResult(
    month: json['month'] as String,
    inflow: Money.parse(json['inflow'] as String),
    outflow: Money.parse(json['outflow'] as String),
    net: Money.parse(json['net'] as String),
  );

  /// AAAA-MM.
  final String month;
  final Money inflow;
  final Money outflow;
  final Money net;
}

class PayablesSummary {
  const PayablesSummary({
    required this.openTotal,
    required this.overdueTotal,
    required this.overdueCount,
    required this.dueNext30DaysTotal,
    required this.paidTotal,
    required this.awaitingAmountCount,
  });

  factory PayablesSummary.fromJson(Map<String, dynamic> json) =>
      PayablesSummary(
        openTotal: Money.parse(json['open_total'] as String),
        overdueTotal: Money.parse(json['overdue_total'] as String),
        overdueCount: json['overdue_count'] as int,
        dueNext30DaysTotal: Money.parse(
          json['due_next_30_days_total'] as String,
        ),
        paidTotal: Money.parse(json['paid_total'] as String),
        awaitingAmountCount: json['awaiting_amount_count'] as int,
      );

  static const empty = PayablesSummary(
    openTotal: Money(0),
    overdueTotal: Money(0),
    overdueCount: 0,
    dueNext30DaysTotal: Money(0),
    paidTotal: Money(0),
    awaitingAmountCount: 0,
  );

  final Money openTotal;
  final Money overdueTotal;
  final int overdueCount;
  final Money dueNext30DaysTotal;
  final Money paidTotal;
  final int awaitingAmountCount;
}

class SummaryRepository {
  const SummaryRepository(this._api);

  final ApiClient _api;

  Future<SpaceSummary> load(int spaceId) async => SpaceSummary.fromJson(
    (await _api.get('/spaces/$spaceId/summary'))['data']
        as Map<String, dynamic>,
  );
}

class CategorySummaryItem {
  const CategorySummaryItem({
    required this.id,
    required this.name,
    required this.icon,
    required this.color,
    required this.total,
    required this.totalCents,
    this.hasChildren = false,
    this.isDirect = false,
    this.composition = const [],
  });

  factory CategorySummaryItem.fromJson(Map<String, dynamic> json) =>
      CategorySummaryItem(
        id: json['id'] as int,
        name: json['name'] as String,
        icon: json['icon'] as String? ?? 'category',
        color: json['color'] as String? ?? '#6B7280',
        total: Money.parse(json['total'] as String),
        totalCents: json['total_cents'] as int,
        hasChildren: json['has_children'] as bool? ?? false,
        isDirect:
            json['is_direct'] as bool? ?? (json['is_parent'] as bool? ?? false),
        composition: (json['composition'] as List? ?? const [])
            .map(
              (item) =>
                  CategorySummaryItem.fromJson(item as Map<String, dynamic>),
            )
            .toList(),
      );

  final int id;
  final String name;
  final String icon;
  final String color;
  final Money total;
  final int totalCents;
  final bool hasChildren;
  final bool isDirect;
  final List<CategorySummaryItem> composition;

  Color get colorValue => CategoryStyleCatalog.colorFromHex(color);
}

class CategoriesSummary {
  const CategoriesSummary({this.expenses = const [], this.incomes = const []});

  factory CategoriesSummary.fromJson(Map<String, dynamic> json) =>
      CategoriesSummary(
        expenses: (json['expenses'] as List? ?? const [])
            .map(
              (item) =>
                  CategorySummaryItem.fromJson(item as Map<String, dynamic>),
            )
            .toList(),
        incomes: (json['incomes'] as List? ?? const [])
            .map(
              (item) =>
                  CategorySummaryItem.fromJson(item as Map<String, dynamic>),
            )
            .toList(),
      );

  static const empty = CategoriesSummary();

  final List<CategorySummaryItem> expenses;
  final List<CategorySummaryItem> incomes;
}
