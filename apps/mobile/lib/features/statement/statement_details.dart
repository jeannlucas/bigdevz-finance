import 'package:flutter/material.dart';

import '../../core/dates.dart';
import '../../core/text_formatters.dart';
import '../../ui/app_tokens.dart';
import '../../ui/side_panel.dart';
import '../agreements/agreement_modal.dart';
import '../auth/auth_models.dart';
import '../payables/payable_modal.dart';
import 'statement_entry.dart';

/// Detalhes de um lançamento: ao lado no computador, de baixo no celular.
Future<void> showStatementDetails(
  BuildContext context, {
  required Space space,
  required StatementLine line,
  required bool obscure,
}) async {
  final wide = MediaQuery.sizeOf(context).width >= 640;
  final openSource = wide
      ? await showSidePanel<bool>(
          context,
          barrierLabel: 'Fechar detalhes',
          builder: (_) => Column(
            children: [
              const SidePanelHeader('Detalhes do lançamento'),
              Expanded(
                child: SingleChildScrollView(
                  child: _Details(line: line, obscure: obscure),
                ),
              ),
            ],
          ),
        )
      : await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => SafeArea(
            child: SingleChildScrollView(
              child: _Details(line: line, obscure: obscure),
            ),
          ),
        );
  if (openSource != true || !context.mounted) return;

  // A conta de origem abre sobre o extrato, com estorno e edição.
  final entry = line.entry;
  if (entry.payableId != null) {
    await showPayableModal(context, space: space, payableId: entry.payableId!);
  } else if (entry.agreementId != null) {
    await showAgreementModal(
      context,
      space: space,
      agreementId: entry.agreementId!,
      initialInstallmentId: entry.installmentId,
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({required this.line, required this.obscure});

  final StatementLine line;
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final entry = line.entry;
    final destination = line.destination;
    final registered = entry.createdAt == null
        ? null
        : DateTime.tryParse(entry.createdAt!);
    final sign = destination != null
        ? ''
        : entry.direction.isCredit
        ? '+ '
        : '- ';

    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 104,
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(child: Text(value, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppTokens.p16,
        0,
        AppTokens.p16,
        AppTokens.p24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            toFinancialUpper(line.title),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppTokens.p4),
          Text(
            '$sign${obscure ? r'R$ ••••••••' : entry.amount.brl}',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppTokens.p12),
          const Divider(height: 1),
          row('Tipo', entry.typeLabel),
          row('Data', formatDateBr(entry.effectiveDate)),
          if (destination == null)
            row('Conta', toFinancialUpper(entry.accountName))
          else ...[
            row('Saiu de', toFinancialUpper(entry.accountName)),
            row('Entrou em', toFinancialUpper(destination.accountName)),
          ],
          if (entry.category != null)
            row('Categoria', entry.category!.fullName),
          if (registered != null)
            row('Registrado em', formatDateTimeBr(registered)),
          if (destination != null)
            Text(
              'O dinheiro só mudou de conta, por isso não conta como entrada '
              'nem como saída.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          if (entry.payableId != null || entry.agreementId != null) ...[
            const SizedBox(height: AppTokens.p16),
            FilledButton.tonal(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(
                entry.payableId != null
                    ? 'Abrir conta a pagar'
                    : 'Abrir conta a receber',
              ),
            ),
            const SizedBox(height: AppTokens.p8),
            Text(
              'Na conta você corrige, estorna ou troca a categoria.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
