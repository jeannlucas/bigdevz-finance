import '../../../core/money.dart';

String formatBrDateTime(String? iso) {
  if (iso == null || iso.trim().isEmpty) return '—';
  final parsed = DateTime.tryParse(iso)?.toLocal();
  if (parsed == null) return iso;
  final d = parsed.day.toString().padLeft(2, '0');
  final m = parsed.month.toString().padLeft(2, '0');
  final y = parsed.year.toString();
  final h = parsed.hour.toString().padLeft(2, '0');
  final min = parsed.minute.toString().padLeft(2, '0');
  return '$d/$m/$y $h:$min';
}

String displayInstitutionName(String? rawName, String pluggyItemId) {
  final trimmed = (rawName ?? '').trim();
  if (trimmed.isEmpty ||
      trimmed.toLowerCase() == 'meupluggy' ||
      trimmed.toLowerCase() == 'meu pluggy') {
    final shortId = pluggyItemId.length > 8
        ? pluggyItemId.substring(0, 8)
        : pluggyItemId;
    return shortId.isEmpty
        ? 'Instituição conectada'
        : 'Instituição ($shortId...)';
  }
  return trimmed;
}

class PluggyStatusResponse {
  const PluggyStatusResponse({
    required this.enabled,
    required this.allowedForUser,
    this.connection,
    this.items = const [],
    this.syncLogs = const [],
  });

  final bool enabled;
  final bool allowedForUser;
  final PluggyConnectionSummary? connection;
  final List<PluggyItemSummary> items;
  final List<PluggySyncLogSummary> syncLogs;

  factory PluggyStatusResponse.fromJson(Map<String, dynamic> json) {
    return PluggyStatusResponse(
      enabled: json['enabled'] == true,
      allowedForUser: json['allowed_for_user'] == true,
      connection: json['connection'] is Map<String, dynamic>
          ? PluggyConnectionSummary.fromJson(
              json['connection'] as Map<String, dynamic>,
            )
          : null,
      items: (json['items'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(PluggyItemSummary.fromJson)
          .toList(),
      syncLogs: (json['sync_logs'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(PluggySyncLogSummary.fromJson)
          .toList(),
    );
  }
}

class PluggyConnectionSummary {
  const PluggyConnectionSummary({
    required this.id,
    required this.label,
    required this.isActive,
    required this.credentialsVersion,
    this.lastValidatedAt,
    this.lastErrorCode,
  });

  final int id;
  final String label;
  final bool isActive;
  final int credentialsVersion;
  final String? lastValidatedAt;
  final String? lastErrorCode;

  factory PluggyConnectionSummary.fromJson(Map<String, dynamic> json) {
    return PluggyConnectionSummary(
      id: (json['id'] as num?)?.toInt() ?? 0,
      label: (json['label'] as String?) ?? 'Meu Pluggy',
      isActive: json['is_active'] == true,
      credentialsVersion: (json['credentials_version'] as num?)?.toInt() ?? 1,
      lastValidatedAt: json['last_validated_at'] as String?,
      lastErrorCode: json['last_error_code'] as String?,
    );
  }
}

class PluggyItemSummary {
  const PluggyItemSummary({
    required this.id,
    required this.pluggyItemId,
    required this.status,
    required this.isConsentExpired,
    this.institutionName,
    this.consentExpiresAt,
    this.lastSyncedAt,
    this.accountLinks = const [],
  });

  final int id;
  final String pluggyItemId;
  final String status;
  final bool isConsentExpired;
  final String? institutionName;
  final String? consentExpiresAt;
  final String? lastSyncedAt;
  final List<PluggyAccountLinkSummary> accountLinks;

  factory PluggyItemSummary.fromJson(Map<String, dynamic> json) {
    return PluggyItemSummary(
      id: (json['id'] as num?)?.toInt() ?? 0,
      pluggyItemId: (json['pluggy_item_id'] as String?) ?? '',
      status: (json['status'] as String?) ?? 'PENDING',
      isConsentExpired: json['is_consent_expired'] == true,
      institutionName: json['institution_name'] as String?,
      consentExpiresAt: json['consent_expires_at'] as String?,
      lastSyncedAt: json['last_synced_at'] as String?,
      accountLinks: (json['account_links'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(PluggyAccountLinkSummary.fromJson)
          .toList(),
    );
  }
}

class PluggyAccountLinkSummary {
  const PluggyAccountLinkSummary({
    required this.id,
    required this.spaceId,
    required this.pluggyAccountId,
    required this.pluggyAccountName,
    required this.pluggyAccountType,
    this.accountId,
    this.cardId,
    this.externalBalanceCents,
    this.externalBalanceAt,
  });

  final int id;
  final int spaceId;
  final String pluggyAccountId;
  final String pluggyAccountName;
  final String pluggyAccountType;
  final int? accountId;
  final int? cardId;
  final int? externalBalanceCents;
  final String? externalBalanceAt;

  factory PluggyAccountLinkSummary.fromJson(Map<String, dynamic> json) {
    return PluggyAccountLinkSummary(
      id: (json['id'] as num?)?.toInt() ?? 0,
      spaceId: (json['space_id'] as num?)?.toInt() ?? 0,
      pluggyAccountId: (json['pluggy_account_id'] as String?) ?? '',
      pluggyAccountName: (json['pluggy_account_name'] as String?) ?? '',
      pluggyAccountType: (json['pluggy_account_type'] as String?) ?? 'BANK',
      accountId: (json['account_id'] as num?)?.toInt(),
      cardId: (json['card_id'] as num?)?.toInt(),
      externalBalanceCents: (json['external_balance_cents'] as num?)?.toInt(),
      externalBalanceAt: json['external_balance_at'] as String?,
    );
  }
}

class PluggySyncLogSummary {
  const PluggySyncLogSummary({
    required this.id,
    required this.status,
    required this.trigger,
    required this.accountsUpdated,
    required this.transactionsImported,
    required this.pendingCount,
    required this.reviewCount,
    this.errorMessage,
    this.finishedAt,
  });

  final int id;
  final String status;
  final String trigger;
  final int accountsUpdated;
  final int transactionsImported;
  final int pendingCount;
  final int reviewCount;
  final String? errorMessage;
  final String? finishedAt;

  factory PluggySyncLogSummary.fromJson(Map<String, dynamic> json) {
    return PluggySyncLogSummary(
      id: (json['id'] as num?)?.toInt() ?? 0,
      status: (json['status'] as String?) ?? 'running',
      trigger: (json['trigger'] as String?) ?? 'manual',
      accountsUpdated: (json['accounts_updated'] as num?)?.toInt() ?? 0,
      transactionsImported:
          (json['transactions_imported'] as num?)?.toInt() ?? 0,
      pendingCount: (json['pending_count'] as num?)?.toInt() ?? 0,
      reviewCount: (json['review_count'] as num?)?.toInt() ?? 0,
      errorMessage: json['error_message'] as String?,
      finishedAt: json['finished_at'] as String?,
    );
  }
}

class PluggyDiscoveredAccount {
  const PluggyDiscoveredAccount({
    required this.pluggyAccountId,
    required this.name,
    required this.type,
    required this.currencyCode,
    this.balance,
  });

  final String pluggyAccountId;
  final String name;
  final String type;
  final String currencyCode;
  final Money? balance;

  factory PluggyDiscoveredAccount.fromJson(Map<String, dynamic> json) {
    return PluggyDiscoveredAccount(
      pluggyAccountId: (json['pluggy_account_id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Conta',
      type: (json['type'] as String?) ?? 'BANK',
      currencyCode: (json['currency_code'] as String?) ?? 'BRL',
      balance: json['balance'] is num
          ? Money(((json['balance'] as num) * 100).round())
          : null,
    );
  }
}

/// Lançamento, conta a pagar ou parcela a receber que combina com o movimento.
class PluggyTarget {
  const PluggyTarget({
    required this.type,
    required this.id,
    required this.title,
    required this.amount,
    required this.dueDate,
  });

  factory PluggyTarget.fromJson(Map<String, dynamic> json) => PluggyTarget(
    type: json['type'] as String,
    id: json['id'] as int,
    title: json['title'] as String,
    amount: Money.parse(json['amount'] as String),
    dueDate: json['due_date'] as String,
  );

  /// movement, payable ou installment.
  final String type;
  final int id;
  final String title;
  final Money amount;
  final String dueDate;
}

class PluggyBalance {
  const PluggyBalance({
    required this.accountId,
    required this.accountName,
    required this.toCheck,
    required this.bank,
    required this.finance,
  });

  factory PluggyBalance.fromJson(Map<String, dynamic> json) => PluggyBalance(
    accountId: json['account_id'] as int,
    accountName: json['account_name'] as String,
    toCheck: json['to_check_count'] as int? ?? 0,
    bank: switch (json['bank_cents']) {
      final int cents => Money(cents),
      _ => null,
    },
    finance: Money(json['finance_cents'] as int),
  );

  final int accountId;
  final String accountName;

  /// Movimentos desta conta à espera de conferência.
  final int toCheck;

  /// Nulo quando o banco ainda não informou o saldo.
  final Money? bank;
  final Money finance;

  int? get differenceCents => bank == null ? null : bank!.cents - finance.cents;
}

typedef PluggyInbox = ({
  Map<String, int> summary,
  List<PluggyImportedTxItem> items,
  List<PluggyBalance> balances,
  int total,
});

class PluggyImportedTxItem {
  const PluggyImportedTxItem({
    required this.id,
    required this.pluggyTransactionId,
    required this.amountCents,
    required this.rawAmountText,
    required this.currencyCode,
    required this.type,
    required this.postedAt,
    required this.description,
    required this.pluggyStatus,
    required this.inboxStatus,
    this.originalCurrencyCode,
    this.originalRawAmountText,
    this.reviewReason,
    this.possibleDuplicateOfMovementId,
    this.possibleTransferTxId,
    this.counterpartyName,
    this.paymentMethod,
    this.suggestion,
    this.accountId,
  });

  final int id;
  final int? accountId;
  final String pluggyTransactionId;
  final int amountCents;
  final String rawAmountText;
  final String currencyCode;
  final String type;
  final String postedAt;
  final String description;
  final String pluggyStatus;
  final String inboxStatus;
  final String? originalCurrencyCode;
  final String? originalRawAmountText;
  final String? reviewReason;
  final int? possibleDuplicateOfMovementId;
  final int? possibleTransferTxId;

  /// Quem pagou ou recebeu, quando o banco informa.
  final String? counterpartyName;
  final String? paymentMethod;
  final PluggyTarget? suggestion;

  bool get isCredit => type == 'credit';

  factory PluggyImportedTxItem.fromJson(Map<String, dynamic> json) {
    return PluggyImportedTxItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      pluggyTransactionId: (json['pluggy_transaction_id'] as String?) ?? '',
      amountCents: (json['amount_cents'] as num?)?.toInt() ?? 0,
      rawAmountText: (json['raw_amount_text'] as String?) ?? '0.00',
      currencyCode: (json['currency_code'] as String?) ?? 'BRL',
      type: (json['type'] as String?) ?? 'debit',
      postedAt: (json['posted_at'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      pluggyStatus: (json['pluggy_status'] as String?) ?? 'POSTED',
      inboxStatus: (json['inbox_status'] as String?) ?? 'pending',
      originalCurrencyCode: json['original_currency_code'] as String?,
      originalRawAmountText: json['original_raw_amount_text'] as String?,
      reviewReason: json['review_reason'] as String?,
      possibleDuplicateOfMovementId:
          (json['possible_duplicate_of_movement_id'] as num?)?.toInt(),
      possibleTransferTxId: (json['possible_transfer_tx_id'] as num?)?.toInt(),
      counterpartyName: json['counterparty_name'] as String?,
      paymentMethod: json['payment_method'] as String?,
      accountId: (json['account_id'] as num?)?.toInt(),
      suggestion: json['suggestion'] is Map<String, dynamic>
          ? PluggyTarget.fromJson(json['suggestion'] as Map<String, dynamic>)
          : null,
    );
  }
}

/// O Meu Pluggy atualiza os bancos sozinho e não aceita atualização forçada:
/// https://docs.pluggy.ai/docs/item
const pluggyRefreshNotice =
    'O Meu Pluggy atualiza os dados dos bancos sozinho, a cada 24 horas. '
    '"Importar agora" traz para o Finance o que já está disponível lá.';

String pluggyImportMessage(List<PluggySyncLogSummary> logs) {
  if (logs.any((log) => log.status != 'success')) {
    return 'A importação falhou ou ficou incompleta. Tente novamente mais tarde.';
  }
  final imported = logs.fold(0, (sum, log) => sum + log.transactionsImported);
  return switch (imported) {
    0 => 'Nenhuma movimentação nova. O Meu Pluggy atualiza a cada 24 horas.',
    1 => '1 movimentação importada.',
    _ => '$imported movimentações importadas.',
  };
}
