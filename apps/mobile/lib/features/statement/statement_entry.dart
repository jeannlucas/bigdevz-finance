import '../../core/money.dart';
import '../categories/category.dart';

enum StatementDirection {
  credit,
  debit;

  bool get isCredit => this == StatementDirection.credit;
  bool get isDebit => this == StatementDirection.debit;
}

/// Lado em que a movimentação conta no resultado do espaço. [internal] só
/// muda de lugar; o estorno fica no lado do original e abate o valor.
enum StatementFlow { inflow, outflow, internal }

class StatementEntry {
  const StatementEntry({
    required this.id,
    required this.accountId,
    required this.accountName,
    required this.effectiveDate,
    required this.amount,
    required this.rawAmountCents,
    required this.direction,
    required this.type,
    required this.description,
    this.name,
    StatementFlow? flow,
    this.payableId,
    this.agreementId,
    this.installmentId,
    this.transferId,
    this.counterpartName,
    this.createdAt,
    this.categoryId,
    this.category,
  }) : flow =
           flow ??
           (direction == StatementDirection.credit
               ? StatementFlow.inflow
               : StatementFlow.outflow);

  factory StatementEntry.fromJson(Map<String, dynamic> json) => StatementEntry(
    id: json['id'] as int,
    accountId: json['account_id'] as int,
    accountName: (json['account_name'] as String?) ?? 'Conta',
    effectiveDate: json['effective_date'] as String,
    amount: Money.parse(json['amount'] as String),
    rawAmountCents: json['raw_amount_cents'] as int,
    direction: json['direction'] == 'credit'
        ? StatementDirection.credit
        : StatementDirection.debit,
    type: (json['type'] as String?) ?? 'movement',
    description: (json['description'] as String?) ?? 'Movimentação',
    name: json['name'] as String?,
    flow: switch (json['flow']) {
      'in' => StatementFlow.inflow,
      'out' => StatementFlow.outflow,
      'internal' => StatementFlow.internal,
      _ => null,
    },
    payableId: json['payable_id'] as int?,
    agreementId: json['agreement_id'] as int?,
    installmentId: json['installment_id'] as int?,
    transferId: json['transfer_id'] as int?,
    counterpartName: json['counterpart_name'] as String?,
    createdAt: json['created_at'] as String?,
    categoryId: json['category_id'] as int?,
    category: json['category'] != null
        ? Category.fromJson(json['category'] as Map<String, dynamic>)
        : null,
  );

  final int id;
  final int accountId;
  final String accountName;
  final String effectiveDate;
  final Money amount;
  final int rawAmountCents;
  final StatementDirection direction;
  final StatementFlow flow;
  final String type;
  final String description;

  /// Nome do cadastro, sem o tipo da movimentação na frente.
  final String? name;
  final int? payableId;
  final int? agreementId;
  final int? installmentId;
  final int? transferId;

  /// A outra conta de uma transferência.
  final String? counterpartName;
  final String? createdAt;
  final int? categoryId;
  final Category? category;

  bool get isReversal => type.endsWith('_reversal');

  String get typeLabel => switch (type) {
    'payment' => 'Pagamento',
    'payment_reversal' => 'Estorno de pagamento',
    'receipt' => 'Recebimento',
    'receipt_reversal' => 'Estorno de recebimento',
    'transfer' => 'Transferência',
    'transfer_reversal' => 'Transferência desfeita',
    'wise_conversion' => 'Conversão de moeda',
    _ => 'Movimentação',
  };

  String get title {
    final other = counterpartName;
    if (transferId != null && other != null) {
      return '$typeLabel ${rawAmountCents < 0 ? 'para' : 'de'} $other';
    }
    return name ?? description;
  }
}

/// Uma linha do extrato. As duas pontas de uma transferência entre contas
/// próprias viram uma linha só: [entry] é a saída e [destination], a entrada.
class StatementLine {
  const StatementLine(this.entry, [this.destination]);

  final StatementEntry entry;
  final StatementEntry? destination;

  String get title => destination == null
      ? entry.title
      : '${entry.accountName} → ${destination!.accountName}';

  static List<StatementLine> merge(List<StatementEntry> entries) {
    String key(StatementEntry e) => '${e.type}-${e.transferId}';
    bool pairable(StatementEntry e) =>
        e.flow == StatementFlow.internal && e.transferId != null;

    final legs = <String, List<StatementEntry>>{};
    for (final entry in entries.where(pairable)) {
      legs.putIfAbsent(key(entry), () => []).add(entry);
    }
    final done = <String>{};
    return [
      for (final entry in entries)
        if (pairable(entry) && legs[key(entry)]!.length == 2) ...[
          if (done.add(key(entry)))
            StatementLine(
              legs[key(entry)]!.firstWhere((e) => e.rawAmountCents < 0),
              legs[key(entry)]!.firstWhere((e) => e.rawAmountCents > 0),
            ),
        ] else
          StatementLine(entry),
    ];
  }
}

/// Entradas e saídas de uma lista. Vendo uma conta só ([singleAccount]), a
/// transferência entre contas próprias também entra ou sai dela.
({int inflow, int outflow, int net}) statementTotals(
  Iterable<StatementEntry> entries, {
  bool singleAccount = false,
}) {
  var inflow = 0;
  var outflow = 0;
  for (final entry in entries) {
    switch (statementFlow(entry, singleAccount: singleAccount)) {
      case StatementFlow.inflow:
        inflow += entry.rawAmountCents;
      case StatementFlow.outflow:
        outflow -= entry.rawAmountCents;
      case StatementFlow.internal:
    }
  }
  return (inflow: inflow, outflow: outflow, net: inflow - outflow);
}

StatementFlow statementFlow(
  StatementEntry entry, {
  required bool singleAccount,
}) => entry.flow != StatementFlow.internal || !singleAccount
    ? entry.flow
    : entry.rawAmountCents < 0
    ? StatementFlow.outflow
    : StatementFlow.inflow;
