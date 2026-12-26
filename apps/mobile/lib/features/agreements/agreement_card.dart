import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/text_formatters.dart';
import '../../ui/app_tokens.dart';
import '../../ui/widgets.dart';
import '../categories/category_badge.dart';
import '../settings/preferences_controller.dart';
import 'agreement.dart';

class AgreementCard extends StatelessWidget {
  const AgreementCard({
    super.key,
    required this.agreement,
    this.activeFilter = 'open',
    this.onTap,
  });

  final Agreement agreement;
  final String activeFilter;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final obscure =
        context.watch<PreferencesController?>()?.obscureValues ?? false;
    final totalCents = agreement.total?.cents ?? 0;
    final progress = totalCents == 0
        ? 0.0
        : (agreement.received.cents / totalCents).clamp(0.0, 1.0);

    final overdueCount = agreement.overdueInstallments;
    final overdueLabel = overdueCount == 1
        ? '1 vencida'
        : '$overdueCount vencidas';

    // Determina se devemos destacar um valor específico do filtro ativo:
    // Filtros: overdue (Vencido), today (A receber hoje), next_30_days (A receber no período)
    final filterMatchingInstallments = _matchingInstallments(
      agreement.installments,
      activeFilter,
    );
    final filterMatchingAmount = filterMatchingInstallments.fold<int>(
      0,
      (sum, inst) => sum + inst.remaining.cents,
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTokens.r16),
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.p16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Linha do Título e Status compacto
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      toFinancialUpper(agreement.description),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (overdueCount > 0)
                    StatusChip(label: overdueLabel, tone: StatusTone.danger)
                  else if (agreement.remaining.isZero)
                    const StatusChip(
                      label: 'Quitada',
                      tone: StatusTone.success,
                    ),
                ],
              ),
              if (agreement.category != null) ...[
                const SizedBox(height: 6),
                CategoryBadge(category: agreement.category!, compact: true),
              ],
              const SizedBox(height: 12),

              // Bloco de Valores: Restante a receber como Herói principal (layout adaptativo)
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: AppTokens.p12,
                runSpacing: AppTokens.p8,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _primaryValueLabel(activeFilter),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color:
                              activeFilter == 'overdue' &&
                                  filterMatchingAmount > 0
                              ? AppTokens.expense
                              : theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      MoneyText(
                        _primaryValue(
                          agreement,
                          activeFilter,
                          filterMatchingAmount,
                        ),
                        obscure: obscure,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color:
                              activeFilter == 'overdue' &&
                                  filterMatchingAmount > 0
                              ? AppTokens.expense
                              : null,
                        ),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _secondaryValueLabel(activeFilter),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      MoneyText(
                        _secondaryValue(agreement, activeFilter),
                        obscure: obscure,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (_hasFilterSubset(activeFilter) &&
                  filterMatchingInstallments.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  _filterInstallmentMotivation(
                    activeFilter,
                    filterMatchingInstallments,
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: activeFilter == 'overdue'
                        ? AppTokens.expense
                        : theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 12),

              // Barra de progresso do recebimento financeiro
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Recebido: ${obscure ? '••••••' : agreement.received.brl}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: AppTokens.income,
                            fontWeight: FontWeight.w600,
                            fontSize: 11,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${(progress * 100).toInt()}%',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 6,
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        agreement.remaining.isZero
                            ? AppTokens.income
                            : theme.colorScheme.primary,
                      ),
                      semanticsLabel:
                          'Recebido da conta: ${obscure ? 'oculto' : agreement.received.brl}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Parcelas e próximo vencimento compactos
              Row(
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 13,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      '${agreement.isRecurring ? 'Recorrência mensal' : '${agreement.paidInstallments} de ${agreement.installmentCount} parcelas pagas'}'
                      '${agreement.nextDueDate != null ? ' · próx. ${formatDateBr(agreement.nextDueDate!)}' : ''}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                        fontSize: 12,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static bool _hasFilterSubset(String filter) =>
      filter == 'overdue' || filter == 'today' || filter == 'next_30_days';

  static List<Installment> _matchingInstallments(
    List<Installment> installments,
    String filter,
  ) {
    if (installments.isEmpty) return const [];
    return switch (filter) {
      'overdue' =>
        installments.where((i) => i.overdue && !i.remaining.isZero).toList(),
      'today' => installments.where((i) {
        if (!i.isAwaitingAmount && i.remaining.isZero) return false;
        // Hoje no fuso canônico da data de vencimento
        final today = toApiDate(DateTime.now());
        return i.dueDate == today;
      }).toList(),
      'next_30_days' => installments.where((i) {
        if (!i.isAwaitingAmount && i.remaining.isZero) return false;
        final due = parseApiDate(i.dueDate);
        final now = DateUtils.dateOnly(DateTime.now());
        final tomorrow = now.add(const Duration(days: 1));
        final in30 = now.add(const Duration(days: 30));
        return !due.isBefore(tomorrow) && !due.isAfter(in30);
      }).toList(),
      _ => const [],
    };
  }

  static String _primaryValueLabel(String filter) => switch (filter) {
    'overdue' => 'Vencido no filtro',
    'today' => 'A receber hoje',
    'next_30_days' => 'A receber no período',
    _ => 'Restante a receber',
  };

  static Money _primaryValue(
    Agreement agreement,
    String filter,
    int filterAmount,
  ) {
    if (_hasFilterSubset(filter) && filterAmount > 0) {
      return Money(filterAmount);
    }
    return agreement.remaining;
  }

  static String _secondaryValueLabel(String filter) {
    if (_hasFilterSubset(filter)) return 'Restante total';
    return 'Valor total';
  }

  static Money _secondaryValue(Agreement agreement, String filter) {
    if (_hasFilterSubset(filter)) {
      return agreement.remaining;
    }
    return agreement.total ?? agreement.received;
  }

  static String _filterInstallmentMotivation(
    String filter,
    List<Installment> items,
  ) {
    final count = items.length;
    final numbers = items.map((i) => i.number).join(', ');
    return switch (filter) {
      'overdue' =>
        count == 1
            ? 'Parcela $numbers vencida'
            : '$count parcelas vencidas (parcelas $numbers)',
      'today' =>
        count == 1
            ? 'Parcela $numbers vence hoje'
            : '$count parcelas vencem hoje (parcelas $numbers)',
      'next_30_days' =>
        count == 1
            ? 'Parcela $numbers vence no período'
            : '$count parcelas vencem no período (parcelas $numbers)',
      _ => count == 1 ? 'Parcela $numbers' : '$count parcelas',
    };
  }
}
