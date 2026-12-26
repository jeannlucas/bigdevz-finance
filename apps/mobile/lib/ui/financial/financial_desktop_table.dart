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

/// Callback de ação rápida para um item financeiro.
typedef FinancialItemActionCallback<T extends FinancialItemView> =
    void Function(T item);

/// Cabeçalho da tabela corporativa densa para Desktop.
class FinancialDesktopTableHeader extends StatelessWidget {
  const FinancialDesktopTableHeader({
    super.key,
    this.isSelectionActive = false,
    this.hasQuickAction = false,
  });

  final bool isSelectionActive;
  final bool hasQuickAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 6),
      child: Row(
        children: [
          if (isSelectionActive) ...[
            const SizedBox(width: 32),
            const SizedBox(width: 8),
          ],
          SizedBox(width: 112, child: Text('Vencimento', style: label)),
          const SizedBox(width: 12),
          Expanded(
            flex: 5,
            child: Text('Descrição / Favorecido', style: label),
          ),
          const SizedBox(width: 12),
          Expanded(flex: 3, child: Text('Categoria', style: label)),
          const SizedBox(width: 12),
          Expanded(flex: 2, child: Text('Tipo / Parcela', style: label)),
          const SizedBox(width: 12),
          SizedBox(width: 110, child: Text('Situação', style: label)),
          const SizedBox(width: 12),
          SizedBox(
            width: 120,
            child: Text('Valor', textAlign: TextAlign.right, style: label),
          ),
          if (hasQuickAction) ...[
            const SizedBox(width: 16),
            SizedBox(
              width: 90,
              child: Text('Ações', textAlign: TextAlign.center, style: label),
            ),
          ],
        ],
      ),
    );
  }
}

/// Linha individual de tabela para Desktop (renderizada sob demanda).
class FinancialDesktopTableRow<T extends FinancialItemView>
    extends StatelessWidget {
  const FinancialDesktopTableRow({
    super.key,
    required this.item,
    this.isFirst = false,
    this.isLast = false,
    this.isSelected = false,
    this.isSelectionActive = false,
    this.onToggleSelect,
    this.onTap,
    this.quickActionLabel,
    this.quickActionIcon,
    this.onQuickAction,
    this.canQuickAction = true,
  });

  final T item;
  final bool isFirst;
  final bool isLast;
  final bool isSelected;
  final bool isSelectionActive;
  final VoidCallback? onToggleSelect;
  final VoidCallback? onTap;
  final String? quickActionLabel;
  final IconData? quickActionIcon;
  final VoidCallback? onQuickAction;
  final bool canQuickAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final obscure =
        context.watch<PreferencesController?>()?.obscureValues ?? false;
    final isSelectable = isSelectionActive && item.isEligibleForBatch;
    final shape = BorderRadius.vertical(
      top: isFirst ? const Radius.circular(AppTokens.r12) : Radius.zero,
      bottom: isLast ? const Radius.circular(AppTokens.r12) : Radius.zero,
    );
    final due = parseApiDate(item.dueDate);

    return Container(
      decoration: BoxDecoration(
        color: isSelected
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.2)
            : theme.colorScheme.surface,
        borderRadius: shape,
        border: Border(
          top: isFirst
              ? BorderSide(
                  color: theme.colorScheme.outlineVariant.withValues(
                    alpha: 0.4,
                  ),
                )
              : BorderSide.none,
          left: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
          right: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
          bottom: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: isSelectionActive
              ? (isSelectable ? onToggleSelect : null)
              : onTap,
          borderRadius: shape,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                // Checkbox de Seleção
                if (isSelectionActive) ...[
                  SizedBox(
                    width: 32,
                    height: 32,
                    child: Checkbox(
                      value: isSelected,
                      onChanged: isSelectable
                          ? (_) => onToggleSelect?.call()
                          : null,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],

                SizedBox(
                  width: 112,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        formatDateBr(item.dueDate),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      // Só o que está perto ou atrasado ganha o prazo.
                      if (!item.isSettled && daysFromToday(due) <= 30)
                        Text(
                          dueLabel(due),
                          style: TextStyle(
                            fontSize: 11,
                            color: item.isOverdue
                                ? theme.colorScheme.error
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),

                // Descrição e Favorecido / Cliente
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Tooltip(
                        message: item.title,
                        waitDuration: const Duration(milliseconds: 300),
                        child: Text(
                          toFinancialUpper(item.title),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (item.counterparty != null &&
                          item.counterparty!.trim().isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          toFinancialUpper(item.counterparty!),
                          style: TextStyle(
                            fontSize: 11,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),

                // Categoria
                Expanded(
                  flex: 3,
                  child: item.category != null && item.category is Category
                      ? Align(
                          alignment: Alignment.centerLeft,
                          child: CategoryBadge(
                            category: item.category as Category,
                            compact: true,
                          ),
                        )
                      : const Text(
                          '—',
                          style: TextStyle(color: Colors.grey, fontSize: 12),
                        ),
                ),
                const SizedBox(width: 12),

                // Tipo / Parcela
                Expanded(
                  flex: 2,
                  child: Text(
                    item.kindLabel,
                    style: TextStyle(
                      fontSize: 12,
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 12),

                // Situação
                SizedBox(
                  width: 110,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    // O estado comum fica em texto: selo só para exceções.
                    child: item.statusTone == StatusTone.neutral
                        ? Text(
                            item.statusLabel,
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          )
                        : StatusChip(
                            label: item.statusLabel,
                            tone: item.statusTone,
                          ),
                  ),
                ),
                const SizedBox(width: 12),

                // Valor
                SizedBox(
                  width: 120,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: item.isAwaitingAmount
                        ? Text(
                            'A informar',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppTokens.warning,
                            ),
                          )
                        : MoneyText(
                            item.pendingAmount ??
                                item.totalAmount ??
                                const Money(0),
                            obscure: obscure,
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                  ),
                ),

                // Ações Rápidas
                if (quickActionLabel != null) ...[
                  const SizedBox(width: 16),
                  SizedBox(
                    width: 90,
                    child: canQuickAction && onQuickAction != null
                        ? FilledButton.tonal(
                            onPressed: onQuickAction,
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              minimumSize: const Size(0, 32),
                              textStyle: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            child: Text(quickActionLabel!),
                          )
                        : Text(
                            '—',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: theme.colorScheme.onSurfaceVariant
                                  .withValues(alpha: 0.5),
                              fontSize: 12,
                            ),
                          ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tabela densa corporativa estática para Desktop (legada/compatibilidade).
class FinancialDesktopTable<T extends FinancialItemView>
    extends StatelessWidget {
  const FinancialDesktopTable({
    super.key,
    required this.items,
    this.isSelectionActive = false,
    this.selectedIds = const {},
    this.onToggleSelect,
    this.onTapItem,
    this.quickActionLabel,
    this.quickActionIcon,
    this.onQuickAction,
    this.isQuickActionEnabled,
  });

  final List<T> items;
  final bool isSelectionActive;
  final Set<int> selectedIds;
  final ValueChanged<int>? onToggleSelect;
  final ValueChanged<T>? onTapItem;
  final String? quickActionLabel;
  final IconData? quickActionIcon;
  final FinancialItemActionCallback<T>? onQuickAction;
  final bool Function(T item)? isQuickActionEnabled;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FinancialDesktopTableHeader(
          isSelectionActive: isSelectionActive,
          hasQuickAction: quickActionLabel != null,
        ),
        for (int i = 0; i < items.length; i++)
          FinancialDesktopTableRow<T>(
            item: items[i],
            isFirst: i == 0,
            isLast: i == items.length - 1,
            isSelected: selectedIds.contains(items[i].id),
            isSelectionActive: isSelectionActive,
            onToggleSelect: () => onToggleSelect?.call(items[i].id),
            onTap: () => onTapItem?.call(items[i]),
            quickActionLabel: quickActionLabel,
            quickActionIcon: quickActionIcon,
            onQuickAction: onQuickAction != null
                ? () => onQuickAction!(items[i])
                : null,
            canQuickAction: isQuickActionEnabled?.call(items[i]) ?? true,
          ),
      ],
    );
  }
}
