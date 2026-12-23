import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../payables/direct_expense_modal.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/text_formatters.dart';
import '../../ui/app_icons.dart';
import '../../ui/app_tokens.dart';
import '../../ui/financial/financial_agenda_view.dart';
import '../../ui/financial/financial_item_view.dart';
import '../../ui/financial/financial_search_bar.dart';
import '../../ui/widgets.dart';
import '../auth/auth_models.dart';
import '../categories/category_badge.dart';
import '../categories/category_filter_chip.dart';
import '../settings/preferences_controller.dart';
import 'agreement.dart';
import 'agreement_form_screen.dart';
import 'agreement_item_adapter.dart';
import 'agreement_modal.dart';
import 'agreements_repository.dart';

class AgreementsTab extends StatefulWidget {
  const AgreementsTab({
    super.key,
    required this.space,
    this.initialFilter = 'open',
    this.initialPeriod,
  });

  final Space space;
  final String initialFilter;
  final FinancialPeriodSelection? initialPeriod;

  @override
  State<AgreementsTab> createState() => _AgreementsTabState();
}

class _AgreementsTabState extends State<AgreementsTab> {
  static const _filters = {
    'open': 'Em aberto',
    'overdue': 'Vencidas',
    'today': 'Hoje',
    'next_30_days': 'Próximos 30 dias',
    'paid': 'Recebidas',
    'all': 'Todas',
  };

  final ScrollController _chipsScrollController = ScrollController();
  final Map<String, GlobalKey> _chipKeys = {
    for (final key in _filters.keys) key: GlobalKey(),
  };

  late String _filter;
  int? _selectedCategoryId;
  bool _canScrollLeft = false;
  bool _canScrollRight = false;
  String _searchQuery = '';
  FinancialSortOption _sortOption = FinancialSortOption.dueDateAsc;
  late FinancialPeriodSelection _periodSelection =
      widget.initialPeriod ??
      (widget.initialFilter == 'overdue'
          ? FinancialPeriodSelection.overdue()
          : FinancialPeriodSelection.currentMonth());
  final Set<FinancialDueDateGroup> _expandedGroups = {
    FinancialDueDateGroup.overdue,
    FinancialDueDateGroup.today,
    FinancialDueDateGroup.next7Days,
    FinancialDueDateGroup.thisMonth,
    FinancialDueDateGroup.future,
    FinancialDueDateGroup.settled,
  };

  @override
  void initState() {
    super.initState();
    if (widget.initialFilter == 'overdue') {
      _filter = 'open';
      _periodSelection =
          widget.initialPeriod ?? FinancialPeriodSelection.overdue();
    } else {
      _filter = widget.initialFilter;
      if (widget.initialPeriod != null) {
        _periodSelection = widget.initialPeriod!;
      }
    }
    _chipsScrollController.addListener(_updateScrollIndicators);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _updateScrollIndicators();
      _ensureSelectedChipVisible();
    });
  }

  @override
  void didUpdateWidget(covariant AgreementsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialFilter != oldWidget.initialFilter ||
        widget.initialPeriod != oldWidget.initialPeriod) {
      setState(() {
        if (widget.initialPeriod != null) {
          _periodSelection = widget.initialPeriod!;
        } else if (widget.initialFilter == 'overdue') {
          _periodSelection = FinancialPeriodSelection.overdue();
        }
        _filter = widget.initialFilter == 'overdue'
            ? 'open'
            : widget.initialFilter;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _ensureSelectedChipVisible();
      });
    }
  }

  @override
  void dispose() {
    _chipsScrollController.removeListener(_updateScrollIndicators);
    _chipsScrollController.dispose();
    super.dispose();
  }

  void _updateScrollIndicators() {
    if (!_chipsScrollController.hasClients) return;
    final position = _chipsScrollController.position;
    final canLeft = position.pixels > 2;
    final canRight = position.pixels < (position.maxScrollExtent - 2);
    if (canLeft != _canScrollLeft || canRight != _canScrollRight) {
      if (mounted) {
        setState(() {
          _canScrollLeft = canLeft;
          _canScrollRight = canRight;
        });
      }
    }
  }

  void _ensureSelectedChipVisible() {
    final key = _chipKeys[_filter];
    final currentContext = key?.currentContext;
    if (currentContext != null) {
      Scrollable.ensureVisible(
        currentContext,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
        alignment: 0.5,
      );
    }
  }

  void _selectFilter(String newFilter) {
    setState(() {
      _filter = newFilter;
      if (newFilter == 'overdue') {
        _periodSelection = FinancialPeriodSelection.overdue();
      } else if (newFilter == 'all' ||
          newFilter == 'today' ||
          newFilter == 'next_30_days') {
        _periodSelection = FinancialPeriodSelection.all();
      } else if (newFilter == 'open') {
        _periodSelection = FinancialPeriodSelection.currentMonth();
      } else if (newFilter == 'paid') {
        _expandedGroups.add(FinancialDueDateGroup.settled);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ensureSelectedChipVisible();
    });
  }

  @override
  Widget build(BuildContext context) {
    final space = widget.space;
    final theme = Theme.of(context);
    final indicatorColor = theme.scaffoldBackgroundColor;

    final textScaler = MediaQuery.textScalerOf(context);
    final chipsHeight = (44.0 * textScaler.scale(1.0) + 8.0).clamp(52.0, 96.0);

    final desktopFilters = MediaQuery.sizeOf(context).width >= 840;
    void clearFilters() => setState(() {
      _filter = 'open';
      _selectedCategoryId = null;
      _searchQuery = '';
      _sortOption = FinancialSortOption.dueDateAsc;
      _periodSelection = FinancialPeriodSelection.currentMonth();
    });

    return Column(
      children: [
        // Cabeçalho da aba Contas a receber com ação principal (layout adaptativo)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.p16,
            AppTokens.p12,
            AppTokens.p16,
            0,
          ),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppTokens.p12,
              runSpacing: AppTokens.p8,
              children: [
                Text(
                  'Contas a receber',
                  style:
                      (desktopFilters
                              ? theme.textTheme.headlineSmall
                              : theme.textTheme.titleMedium)
                          ?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (desktopFilters)
                      OutlinedButton.icon(
                        onPressed: () =>
                            showDirectIncomeModal(context, space: space),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        icon: const Icon(Icons.savings_outlined, size: 16),
                        label: const Text('Registrar receita recebida'),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: () =>
                          showAgreementFormModal(context, space: space),
                      icon: const AppIcon(AppIcons.add, size: 18),
                      label: const Text('Nova conta a receber'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        // Barra de filtros com ChoiceChip e indicador de rolagem fluído e sutil
        if (desktopFilters)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: FinancialFilterPanel(
              period: FinancialPeriodBar(
                selection: _periodSelection,
                onChanged: (period) =>
                    setState(() => _periodSelection = period),
              ),
              onClear:
                  _filter != 'open' ||
                      _selectedCategoryId != null ||
                      _searchQuery.isNotEmpty ||
                      !_periodSelection.isCurrentMonth()
                  ? clearFilters
                  : null,
              controls: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Situação',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  for (final entry in _filters.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: _filter == entry.key,
                      onSelected: (_) => _selectFilter(entry.key),
                    ),
                  CategoryFilterChip(
                    spaceId: space.id,
                    type: 'income',
                    selectedCategoryId: _selectedCategoryId,
                    onChanged: (id) => setState(() => _selectedCategoryId = id),
                  ),
                ],
              ),
            ),
          )
        else
          SizedBox(
            height: chipsHeight,
            child: Stack(
              children: [
                ListView(
                  controller: _chipsScrollController,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.p16,
                    vertical: 6,
                  ),
                  children: [
                    for (final MapEntry(key: value, value: label)
                        in _filters.entries)
                      Padding(
                        key: _chipKeys[value],
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(label),
                          selected: _filter == value,
                          onSelected: (_) => _selectFilter(value),
                        ),
                      ),
                    CategoryFilterChip(
                      spaceId: space.id,
                      type: 'income',
                      selectedCategoryId: _selectedCategoryId,
                      onChanged: (catId) =>
                          setState(() => _selectedCategoryId = catId),
                    ),
                  ],
                ),
                // Gradiente / seta sutil à esquerda
                if (_canScrollLeft)
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: Container(
                        width: 28,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [
                              indicatorColor,
                              indicatorColor.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.only(left: 4),
                        child: Icon(
                          Icons.chevron_left_rounded,
                          size: 16,
                          color: theme.colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.6,
                          ),
                        ),
                      ),
                    ),
                  ),
                // Gradiente / seta sutil à direita
                if (_canScrollRight)
                  Positioned(
                    right: 0,
                    top: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: Container(
                        width: 28,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.centerRight,
                            end: Alignment.centerLeft,
                            colors: [
                              indicatorColor,
                              indicatorColor.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: theme.colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.6,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: LoadView<AgreementsListResult>(
            key: ValueKey(
              'agreements-$_filter-${space.id}-$_selectedCategoryId',
            ),
            load: () => context.read<AgreementsRepository>().list(
              space.id,
              status: _filter,
              categoryId: _selectedCategoryId,
            ),
            isEmpty: (result) => result.items.isEmpty,
            emptyWithData: (context, result, _) {
              if (result.totalCount == 0 &&
                  _selectedCategoryId == null &&
                  _filter == 'open') {
                return FinancialEmptyPanel(
                  icon: AppIcons.receivables,
                  title: 'Você ainda não tem contas a receber',
                  message: 'Cadastre uma receita avulsa, parcelada ou recorrente para acompanhar os vencimentos.',
                  action: FilledButton.tonal(
                    onPressed: () =>
                        showAgreementFormModal(context, space: space),
                    child: const Text('Cadastrar receita'),
                  ),
                );
              }
              return FinancialEmptyPanel(
                icon: AppIcons.receivables,
                title: 'Nenhuma conta a receber neste filtro',
                message: 'Ajuste o período, a situação ou a categoria para consultar outras contas.',
                action: OutlinedButton(
                  onPressed: () {
                    clearFilters();
                    _selectFilter('all');
                  },
                  child: const Text('Ver todas'),
                ),
              );
            },
            builder: (context, result, refresh) {
              final agreements = result.items;
              final isDesktop = MediaQuery.sizeOf(context).width >= 840;

              final List<AgreementInstallmentItemAdapter> installmentAdapters =
                  [];
              for (final agreement in agreements) {
                if (agreement.installments.isNotEmpty) {
                  for (final installment in agreement.installments) {
                    final adapter = AgreementInstallmentItemAdapter(
                      agreement: agreement,
                      installment: installment,
                    );
                    if (adapter.matchesStatus(_filter)) {
                      installmentAdapters.add(adapter);
                    }
                  }
                }
              }

              final now = DateTime.now();
              final startOfRefMonth =
                  _periodSelection.type == FinancialPeriodType.month &&
                      _periodSelection.referenceMonth != null
                  ? DateTime(
                      _periodSelection.referenceMonth!.year,
                      _periodSelection.referenceMonth!.month,
                      1,
                    )
                  : DateTime(now.year, now.month, 1);
              final overdueCount = installmentAdapters.where((a) {
                if (a.isSettled) return false;
                final due = parseApiDate(a.dueDate);
                return due.isBefore(startOfRefMonth);
              }).length;

              final filteredAdapters = filterAndSortFinancialItems(
                installmentAdapters,
                query: _searchQuery,
                sort: _sortOption,
                periodSelection: _periodSelection,
                categoryId: _selectedCategoryId,
              );

              return RefreshIndicator(
                onRefresh: refresh,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1280),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppTokens.p16,
                        4,
                        AppTokens.p16,
                        0,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                Text(
                                  agreements.length == 1
                                      ? '1 conta a receber'
                                      : '${agreements.length} contas a receber',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                if (filteredAdapters.length !=
                                    installmentAdapters.length)
                                  Text(
                                    '${filteredAdapters.length} no período',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.primary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (!desktopFilters)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: FinancialPeriodBar(
                                selection: _periodSelection,
                                overdueCount: overdueCount,
                                onChanged: (sel) =>
                                    setState(() => _periodSelection = sel),
                              ),
                            ),
                          FinancialOverdueBanner(
                            overdueCount: overdueCount,
                            isOverdueMode:
                                _periodSelection.type ==
                                FinancialPeriodType.overdue,
                            onViewOverdue: () => setState(
                              () => _periodSelection =
                                  FinancialPeriodSelection.overdue(),
                            ),
                            onReturnToMonth: () => setState(
                              () => _periodSelection =
                                  FinancialPeriodSelection.currentMonth(),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: FinancialSearchBar(
                              query: _searchQuery,
                              onQueryChanged: (q) =>
                                  setState(() => _searchQuery = q),
                              sort: _sortOption,
                              onSortChanged: (s) =>
                                  setState(() => _sortOption = s),
                              hintText: 'Buscar por descrição ou cliente...',
                              activeFiltersCount:
                                  (_searchQuery.isNotEmpty ? 1 : 0) +
                                  (_filter != 'open' ? 1 : 0) +
                                  (!_periodSelection.isCurrentMonth() ? 1 : 0) +
                                  (_selectedCategoryId != null ? 1 : 0),
                              onOpenFilters: desktopFilters
                                  ? null
                                  : () => showFinancialFiltersSheet(
                                      context: context,
                                      currentStatus: _filter,
                                      statusOptions: _filters,
                                      onStatusSelected: _selectFilter,
                                      currentCategoryId: _selectedCategoryId,
                                      onCategorySelected: (c) => setState(
                                        () => _selectedCategoryId = c,
                                      ),
                                      spaceId: space.id,
                                      categoryType: 'income',
                                    ),
                              activeFilterChips: [
                                if (_filter != 'open')
                                  InputChip(
                                    label: Text(
                                      'Situação: ${_filters[_filter] ?? _filter}',
                                    ),
                                    onDeleted: () => _selectFilter('open'),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                if (!_periodSelection.isCurrentMonth())
                                  InputChip(
                                    label: Text(
                                      'Período: ${_periodSelection.label}',
                                    ),
                                    onDeleted: () => setState(
                                      () => _periodSelection =
                                          FinancialPeriodSelection.currentMonth(),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                if (_selectedCategoryId != null)
                                  InputChip(
                                    label: const Text('Categoria filtrada'),
                                    onDeleted: () => setState(
                                      () => _selectedCategoryId = null,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                              ],
                              onClearAllFilters: () => setState(() {
                                _searchQuery = '';
                                _filter = 'open';
                                _periodSelection =
                                    FinancialPeriodSelection.currentMonth();
                                _selectedCategoryId = null;
                                _sortOption = FinancialSortOption.dueDateAsc;
                              }),
                            ),
                          ),
                          Expanded(
                            child:
                                FinancialAgendaView<
                                  AgreementInstallmentItemAdapter
                                >(
                                  items: filteredAdapters,
                                  isDesktop: isDesktop,
                                  expandedGroups: _expandedGroups,
                                  onToggleGroup: (group) => setState(() {
                                    if (_expandedGroups.contains(group)) {
                                      _expandedGroups.remove(group);
                                    } else {
                                      _expandedGroups.add(group);
                                    }
                                  }),
                                  onTapItem: (adapter) => showAgreementModal(
                                    context,
                                    space: space,
                                    agreementId: adapter.agreement.id,
                                    onUpdated: refresh,
                                  ),
                                  quickActionLabel: 'Receber',
                                  isQuickActionEnabled: (adapter) =>
                                      !adapter.isSettled &&
                                      adapter.installment.status !=
                                          InstallmentStatus.paid &&
                                      (adapter.installment.isAwaitingAmount ||
                                          adapter.installment.remaining.cents >
                                              0),
                                  onQuickAction: (adapter) =>
                                      showAgreementModal(
                                        context,
                                        space: space,
                                        agreementId: adapter.agreement.id,
                                        initialInstallmentId:
                                            adapter.installment.id,
                                        onUpdated: refresh,
                                      ),
                                  singularLabel: 'parcela a receber',
                                  pluralLabel: 'parcelas a receber',
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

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
