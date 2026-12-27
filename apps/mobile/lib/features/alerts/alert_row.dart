import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../ui/app_icons.dart';
import '../../ui/app_tokens.dart';
import '../../core/api_client.dart';
import '../agreements/agreement_modal.dart';
import '../auth/auth_models.dart';
import '../integrations/presentation/integrations_screen.dart';
import '../payables/payable_modal.dart';
import 'alerts_repository.dart';

extension AlertPresentation on AlertItem {
  bool get isReceivable => type.startsWith('installment');
  bool get isAwaitingAmount => type == 'awaiting_amount';

  /// Avisos do banco não têm vencimento nem valor.
  bool get isBankToCheck => type == 'bank_to_check';
  bool get isBankConnection => type == 'bank_connection';
  bool get isBank => isBankToCheck || isBankConnection;

  int get daysToDue =>
      dueDate == null ? 0 : daysFromToday(parseApiDate(dueDate!));

  String get actionLabel => isBankToCheck
      ? 'Conferir'
      : isBankConnection
      ? 'Ver conexão'
      : isAwaitingAmount
      ? 'Informar valor'
      : isReceivable
      ? 'Receber'
      : 'Pagar';

  /// Prazo em linguagem comum, com o que falta fazer.
  String get detail {
    if (isBank) return description;
    final when = dueLabel(
      dueDate == null ? DateTime.now() : parseApiDate(dueDate!),
    );
    if (isAwaitingAmount) return '$when, falta informar o valor';
    return isReceivable ? 'A receber. $when' : when;
  }
}

/// Abre a conta do aviso, pronta para pagar, receber ou informar o valor.
void openAlert(
  BuildContext context, {
  required Space space,
  required AlertItem alert,
  required VoidCallback onFallback,
  required VoidCallback onOpenBankCheck,
}) {
  if (alert.isBankToCheck) return onOpenBankCheck();
  if (alert.isBankConnection) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => IntegrationsScreen(
          apiClient: context.read<ApiClient>(),
          activeSpaceId: space.id,
          activeSpaceLabel: space.name,
        ),
      ),
    );
    return;
  }
  final agreementId = alert.agreementId;
  if (!alert.isReceivable) {
    showPayableModal(
      context,
      space: space,
      payableId: alert.targetId,
      initialPaying: !alert.isAwaitingAmount,
    );
  } else if (agreementId != null) {
    showAgreementModal(
      context,
      space: space,
      agreementId: agreementId,
      initialInstallmentId: alert.targetId,
    );
  } else {
    onFallback();
  }
}

/// Um aviso: o que é, para quando, quanto e o botão que resolve.
/// Sem [onDismiss], mostra só o essencial, em uma linha.
class AlertRow extends StatelessWidget {
  const AlertRow({
    super.key,
    required this.alert,
    required this.obscure,
    required this.onResolve,
    this.onRead,
    this.onDismiss,
  });

  final AlertItem alert;
  final bool obscure;
  final VoidCallback onResolve;
  final VoidCallback? onRead;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final late = alert.isBank ? alert.isCritical : alert.daysToDue < 0;
    final color = late
        ? scheme.error
        : alert.daysToDue == 0 && !alert.isBank
        ? AppTokens.warning
        : scheme.primary;
    final amount = alert.isAwaitingAmount ? null : alert.amount;
    final compact = onDismiss == null;
    final muted = alert.isRead && !compact;

    final icon = CircleAvatar(
      radius: 16,
      backgroundColor: color.withValues(alpha: 0.12),
      child: AppIcon(
        alert.isBank
            ? AppIcons.reconcile
            : alert.isReceivable
            ? AppIcons.moneyIn
            : AppIcons.moneyOut,
        size: 16,
        color: color,
      ),
    );
    final name = Text(
      alert.name ?? alert.title,
      maxLines: compact ? 1 : null,
      overflow: compact ? TextOverflow.ellipsis : null,
      style: theme.textTheme.bodyMedium?.copyWith(
        fontWeight: muted ? FontWeight.w500 : FontWeight.w600,
        color: muted ? scheme.onSurfaceVariant : scheme.onSurface,
      ),
    );
    final detail = Text(
      alert.detail,
      style: theme.textTheme.bodySmall?.copyWith(
        color: late ? scheme.error : scheme.onSurfaceVariant,
      ),
    );
    final value = amount == null
        ? null
        : Text(
            obscure ? r'R$ ••••••••' : amount.brl,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          );
    final action = OutlinedButton(
      onPressed: onResolve,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      child: Text(
        alert.actionLabel,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );

    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            icon,
            const SizedBox(width: AppTokens.p12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  name,
                  // O valor acompanha o prazo para o nome não ser cortado.
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [?value, detail],
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppTokens.p8),
            action,
          ],
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            icon,
            const SizedBox(width: AppTokens.p12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: name),
                        if (value != null) ...[
                          const SizedBox(width: AppTokens.p8),
                          value,
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  detail,
                  const SizedBox(height: AppTokens.p4),
                  Wrap(
                    spacing: AppTokens.p4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      action,
                      if (onRead != null)
                        TextButton(
                          onPressed: onRead,
                          child: const Text('Marcar como lida'),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppTokens.p12,
                          ),
                          child: Text(
                            'Lida',
                            style: theme.textTheme.labelSmall,
                          ),
                        ),
                      TextButton(
                        onPressed: onDismiss,
                        child: const Text('Dispensar'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
