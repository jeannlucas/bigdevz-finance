import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/text_formatters.dart';
import '../../features/categories/category.dart';
import '../../features/categories/category_badge.dart';
import '../../features/settings/preferences_controller.dart';
import '../app_tokens.dart';
import '../widgets.dart';
import 'financial_item_view.dart';

/// Conta no celular: descrição e prazo à esquerda, valor e ação à direita.
class FinancialMobileCard<T extends FinancialItemView> extends StatelessWidget {
  const FinancialMobileCard({
    super.key,
    required this.item,
    this.isSelectionActive = false,
    this.isSelected = false,
    this.onToggleSelect,
    this.onTap,
    this.quickActionLabel,
    this.onQuickAction,
    this.canQuickAction = true,
  });

  final T item;
  final bool isSelectionActive;
  final bool isSelected;
  final VoidCallback? onToggleSelect;
  final VoidCallback? onTap;
  final String? quickActionLabel;
  final VoidCallback? onQuickAction;
  final bool canQuickAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final obscure =
        context.watch<PreferencesController?>()?.obscureValues ?? false;
    final isSelectable = isSelectionActive && item.isEligibleForBatch;
    final late = item.isOverdue && !item.isSettled;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final due = parseApiDate(item.dueDate);
    final total = item.totalAmount;
    final paid = item.paidAmount;
    final showsAction =
        quickActionLabel != null &&
        !isSelectionActive &&
        canQuickAction &&
        onQuickAction != null;

    final title = Text(
      toFinancialUpper(item.title),
      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
    final value = item.isAwaitingAmount
        ? Text(
            'A informar',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: AppTokens.warning,
            ),
          )
        : MoneyText(
            item.pendingAmount ?? total ?? const Money(0),
            obscure: obscure,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          );
    final deadline = Text(
      item.isSettled
          ? 'Vencimento ${formatDateBr(item.dueDate)}'
          : daysFromToday(due) <= 30
          ? '${dueLabel(due)} · ${formatDayMonth(item.dueDate)}'
          : 'Vence em ${formatDateBr(item.dueDate)}',
      style: muted?.copyWith(
        color: late ? scheme.error : null,
        fontWeight: late ? FontWeight.w600 : null,
      ),
    );
    final details = Wrap(
      spacing: AppTokens.p8,
      runSpacing: AppTokens.p4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (item.counterparty case final name? when name.trim().isNotEmpty)
          Text(toFinancialUpper(name), style: muted),
        Text(item.kindLabel, style: muted),
        if (item.category case final Category category)
          CategoryBadge(category: category, compact: true),
        // O estado comum não precisa de selo: só exceções e encerradas.
        if (item.isSettled ||
            (item.statusTone != StatusTone.neutral && !item.isAwaitingAmount))
          StatusChip(label: item.statusLabel, tone: item.statusTone),
      ],
    );
    final partial = item.isPartial && paid != null && total != null
        ? Text(
            obscure ? 'Pago em parte' : 'Pago ${paid.brl} de ${total.brl}',
            style: muted,
          )
        : null;
    final action = showsAction
        ? FilledButton.tonal(
            onPressed: onQuickAction,
            style: FilledButton.styleFrom(
              minimumSize: const Size(80, 40),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              textStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(quickActionLabel!),
          )
        : null;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: isSelected
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTokens.r16),
              side: BorderSide(color: scheme.primary, width: 1.5),
            )
          : null,
      child: InkWell(
        onTap: isSelectionActive
            ? (isSelectable ? onToggleSelect : null)
            : onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isSelectionActive) ...[
                SizedBox.square(
                  dimension: 24,
                  child: Checkbox(
                    value: isSelected,
                    onChanged: isSelectable
                        ? (_) => onToggleSelect?.call()
                        : null,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                const SizedBox(width: AppTokens.p12),
              ],
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // Letra ampliada: empilha para nada ser cortado.
                    final stacked =
                        constraints.maxWidth <
                        MediaQuery.textScalerOf(context).scale(230);
                    if (stacked) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: AppTokens.p4,
                        children: [
                          title,
                          deadline,
                          details,
                          ?partial,
                          Align(alignment: Alignment.centerRight, child: value),
                          if (action != null)
                            Align(
                              alignment: Alignment.centerRight,
                              child: action,
                            ),
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: AppTokens.p4,
                            children: [title, deadline, details, ?partial],
                          ),
                        ),
                        const SizedBox(width: AppTokens.p12),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          spacing: AppTokens.p8,
                          children: [value, ?action],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
