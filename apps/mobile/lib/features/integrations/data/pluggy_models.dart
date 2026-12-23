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
  });

  final String pluggyAccountId;
  final String name;
  final String type;
  final String currencyCode;

  factory PluggyDiscoveredAccount.fromJson(Map<String, dynamic> json) {
    return PluggyDiscoveredAccount(
      pluggyAccountId: (json['pluggy_account_id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Conta',
      type: (json['type'] as String?) ?? 'BANK',
      currencyCode: (json['currency_code'] as String?) ?? 'BRL',
    );
  }
}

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
  });

  final int id;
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
    );
  }
}
