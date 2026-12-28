import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../features/auth/session_controller.dart';
import '../../features/categories/category_filter_chip.dart';
import '../../features/settings/preferences_controller.dart';
import '../app_icons.dart';
import '../app_tokens.dart';
import '../widgets.dart';
import 'financial_agenda_view.dart';
import 'financial_item_view.dart';
import 'financial_search_bar.dart';

/// Textos que mudam entre A pagar e A receber.
class FinancialAgendaWords {
  const FinancialAgendaWords({
    required this.title,
    required this.searchHint,
    required this.singular,
    required this.plural,
    required this.pending,
    required this.settled,
    required this.action,
  });

  final String title;
  final String searchHint;
  final String singular;
  final String plural;
  final String pending;
  final String settled;
  final String action;
}

/// Ações do título, menores que o botão principal "Lançar".
const compactActionStyle = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size(0, 40)),
  padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
  textStyle: WidgetStatePropertyAll(
    TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
  ),
);

/// Itens da situação consultada e o total de cadastros do espaço, quando a
/// API informa; zero indica que nada foi cadastrado ainda.
typedef FinancialAgendaData<T> = ({List<T> items, int? totalCount});

/// Base de A pagar e A receber: filtros, resumo do período e agenda por prazo.
class FinancialAgendaPage<T extends FinancialItemView> extends StatefulWidget {
  const FinancialAgendaPage({
    super.key,
    required this.spaceId,
    required this.words,
    required this.filters,
    required this.categoryType,
    required this.load,
    required this.loadSettled,
    required this.actions,
    required this.emptyBuilder,
    required this.onOpen,
    required this.onAction,
    required this.canAct,
    this.hiddenFilters = const {},
    this.initialFilter = 'open',
    this.initialPeriod,
    this.banner,
    this.onPayBatch,
  });

  final int spaceId;
  final FinancialAgendaWords words;
  final Map<String, String> filters;

  /// Situações que só aparecem quando já estão ativas.
  final Set<String> hiddenFilters;
  final String categoryType;
  final String initialFilter;
  final FinancialPeriodSelection? initialPeriod;
  final Future<FinancialAgendaData<T>> Function(String status, int? categoryId)
  load;

  /// O que já foi quitado com vencimento no intervalo.
  final Future<List<T>> Function(DateTime from, DateTime to, int? categoryId)
  loadSettled;
  final List<Widget> actions;
  final Widget? Function(int? totalCount) emptyBuilder;
  final void Function(T item, Future<void> Function() refresh) onOpen;
  final void Function(T item, Future<void> Function() refresh) onAction;
  final bool Function(T item) canAct;
  final Widget? banner;

  /// Pagamento em lote; sem ele, a seleção não é oferecida.
  final void Function(List<T> items, VoidCallback onCompleted)? onPayBatch;

  @override
  State<FinancialAgendaPage<T>> createState() => _FinancialAgendaPageState<T>();
}

class _FinancialAgendaPageState<T extends FinancialItemView>
    extends State<FinancialAgendaPage<T>> {
  late String _filter;
  late FinancialPeriodSelection _period;
  int? _categoryId;
  String _query = '';
  FinancialSortOption _sort = FinancialSortOption.dueDateAsc;
  final _expanded = {...FinancialDueDateGroup.values};
  final _selectedChip = GlobalKey();

  bool _selecting = false;
  final _selectedIds = <int>{};

  FinancialAgendaData<T>? _data;
  Object? _error;
  bool _loading = true;
  int _ticket = 0;
  int? _seenVersion;

  List<T>? _settled;
  int _settledTicket = 0;

  @override
  void initState() {
    super.initState();
    _applyInitialFilter();
  }

  @override
  void didUpdateWidget(covariant FinancialAgendaPage<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialFilter != oldWidget.initialFilter ||
        widget.initialPeriod != oldWidget.initialPeriod) {
      _applyInitialFilter();
      _data = null;
      _load(inBuild: true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final version = Provider.of<SessionController>(context).dataVersion;
    if (version != _seenVersion) {
      _seenVersion = version;
      _load(inBuild: true);
    }
  }

  void _applyInitialFilter() {
    _filter = widget.initialFilter == 'overdue' ? 'open' : widget.initialFilter;
    _period = widget.initialPeriod ?? _periodFor(widget.initialFilter);
    _revealSelectedChip();
  }

  /// Período que faz sentido para cada situação.
  static FinancialPeriodSelection _periodFor(String filter) => switch (filter) {
    'overdue' => const FinancialPeriodSelection.overdue(),
    'open' || 'paid' || 'cancelled' => FinancialPeriodSelection.currentMonth(),
    _ => const FinancialPeriodSelection.all(),
  };

  Future<void> _load({bool inBuild = false}) async {
    final ticket = ++_ticket;
    void start() {
      _loading = true;
      _error = null;
    }

    inBuild ? start() : setState(start);
    try {
      final request = widget.load(_filter, _categoryId);
      _loadSettled();
      final data = await request;
      if (!mounted || ticket != _ticket) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || ticket != _ticket) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  /// Complemento do resumo: se falhar, a lista continua e o total quitado some.
  Future<void> _loadSettled() async {
    final ticket = ++_settledTicket;
    _settled = null;
    final from = _period.startDate;
    final to = _period.endDate;
    if (_filter != 'open' || from == null || to == null) return;
    try {
      final settled = await widget.loadSettled(from, to, _categoryId);
      if (!mounted || ticket != _settledTicket) return;
      setState(() => _settled = settled);
    } catch (_) {}
  }

  void _selectFilter(String filter) {
    setState(() {
      _filter = filter;
      final keepsPeriod =
          (filter == 'paid' || filter == 'cancelled') &&
          _period.type != FinancialPeriodType.overdue;
      if (!keepsPeriod) _period = _periodFor(filter);
      _data = null;
    });
    _load();
    _revealSelectedChip();
  }

  void _selectPeriod(FinancialPeriodSelection period) {
    setState(() => _period = period);
    _loadSettled();
  }

  void _selectCategory(int? id) {
    setState(() {
      _categoryId = id;
      _data = null;
    });
    _load();
  }

  void _clearFilters({String filter = 'open'}) {
    _categoryId = null;
    _query = '';
    _sort = FinancialSortOption.dueDateAsc;
    _period = _periodFor(filter);
    _selectFilter(filter);
  }

  bool get _hasActiveFilters =>
      _filter != 'open' ||
      _categoryId != null ||
      _query.isNotEmpty ||
      !_period.isCurrentMonth();

  /// No celular os filtros rolam de lado; o ativo precisa estar à vista.
  void _revealSelectedChip() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _selectedChip.currentContext;
      final box = chip?.findRenderObject();
      if (chip == null || box == null) return;
      final scrollable = Scrollable.maybeOf(chip, axis: Axis.horizontal);
      scrollable?.position.ensureVisible(
        box,
        alignment: 0.5,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
      );
    });
  }

  void _stopSelecting() {
    if (!mounted) return;
    setState(() {
      _selecting = false;
      _selectedIds.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final desktop = MediaQuery.sizeOf(context).width >= 840;
    final side = desktop ? AppTokens.p24 : AppTokens.p16;
    final data = _data;
    final items = data?.items ?? <T>[];
    final visible = filterAndSortFinancialItems(
      items,
      query: _query,
      sort: _sort,
      periodSelection: _period,
      categoryId: _categoryId,
    );
    final eligible = widget.onPayBatch == null
        ? <T>[]
        : visible.where((item) => item.isEligibleForBatch).toList();
    // Só o que está na tela pode ser pago em lote.
    final selected = eligible
        .where((item) => _selectedIds.contains(item.id))
        .toList();
    final overdueElsewhere = items
        .where((item) => item.isOverdue && !_period.matches(item.dueDate))
        .length;

    return Stack(
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1280),
            child: RefreshIndicator(
              onRefresh: _load,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 16, side, 12),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (widget.banner case final banner?) ...[
                            banner,
                            const SizedBox(height: AppTokens.p12),
                          ],
                          _buildTitle(),
                          const SizedBox(height: AppTokens.p12),
                          _buildFilters(desktop, overdueElsewhere),
                          const SizedBox(height: AppTokens.p16),
                          if (_error != null && data != null) ...[
                            _StaleNotice(onRetry: _load),
                            const SizedBox(height: AppTokens.p12),
                          ],
                          FinancialOverdueBanner(
                            overdueCount: overdueElsewhere,
                            isOverdueMode:
                                _period.type == FinancialPeriodType.overdue,
                            onViewOverdue: () => _selectPeriod(
                              const FinancialPeriodSelection.overdue(),
                            ),
                            onReturnToMonth: () => _filter == 'overdue'
                                ? _selectFilter('open')
                                : _selectPeriod(
                                    FinancialPeriodSelection.currentMonth(),
                                  ),
                          ),
                          if (visible.isNotEmpty ||
                              (_settled ?? const []).isNotEmpty)
                            _Summary(
                              words: widget.words,
                              filter: _filter,
                              visible: visible,
                              settled: _settledInView,
                            ),
                          if (eligible.isNotEmpty) _buildSelection(eligible),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    sliver: _buildBody(desktop, data, visible, selected),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height:
                          AppTokens.launchClearance +
                          (selected.isEmpty ? 0 : 80),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (selected.isNotEmpty)
          Positioned(
            // No celular, fica acima do botão "Lançar".
            bottom: desktop ? 16 : 80,
            left: 16,
            right: 16,
            child: _BatchBar(
              total: selected.fold(
                0,
                (sum, item) => sum + (item.pendingAmount?.cents ?? 0),
              ),
              count: selected.length,
              onPay: () => widget.onPayBatch!(selected, () {
                _stopSelecting();
                if (mounted) _load();
              }),
            ),
          ),
      ],
    );
  }

  /// Quitados no período que também passam pela busca.
  List<T>? get _settledInView {
    final settled = _settled;
    if (settled == null) return null;
    return filterAndSortFinancialItems(
      settled,
      query: _query,
      periodSelection: _period,
      categoryId: _categoryId,
    );
  }

  Widget _buildTitle() {
    final theme = Theme.of(context);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppTokens.p12,
      runSpacing: AppTokens.p8,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                widget.words.title,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (_loading && _data != null) ...[
              const SizedBox(width: AppTokens.p8),
              const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ],
          ],
        ),
        Wrap(
          spacing: AppTokens.p8,
          runSpacing: AppTokens.p4,
          children: widget.actions,
        ),
      ],
    );
  }

  Widget _buildFilters(bool desktop, int overdueElsewhere) {
    final period = FinancialPeriodBar(
      selection: _period,
      overdueCount: overdueElsewhere,
      onChanged: _selectPeriod,
    );
    final search = Row(
      children: [
        Expanded(
          child: CompactSearchField(
            query: _query,
            hintText: widget.words.searchHint,
            onChanged: (text) => setState(() => _query = text),
          ),
        ),
        const SizedBox(width: AppTokens.p4),
        FinancialSortButton(
          sort: _sort,
          showLabel: desktop,
          onChanged: (sort) => setState(() => _sort = sort),
        ),
      ],
    );
    final chips = [
      for (final MapEntry(:key, :value) in widget.filters.entries)
        if (!widget.hiddenFilters.contains(key) || _filter == key)
          ChoiceChip(
            key: _filter == key ? _selectedChip : ValueKey('filter-$key'),
            label: Text(value),
            showCheckmark: false,
            selected: _filter == key,
            onSelected: (_) => _selectFilter(key),
          ),
      CategoryFilterChip(
        spaceId: widget.spaceId,
        type: widget.categoryType,
        selectedCategoryId: _categoryId,
        onChanged: _selectCategory,
      ),
      if (_hasActiveFilters)
        TextButton(
          onPressed: _clearFilters,
          child: const Text('Limpar filtros'),
        ),
    ];

    if (desktop) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(width: 280, child: period),
              const SizedBox(width: AppTokens.p12),
              Expanded(child: search),
            ],
          ),
          const SizedBox(height: AppTokens.p12),
          Wrap(
            spacing: AppTokens.p8,
            runSpacing: AppTokens.p8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: chips,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        period,
        const SizedBox(height: AppTokens.p8),
        search,
        const SizedBox(height: AppTokens.p8),
        SingleChildScrollView(
          key: const ValueKey('agenda-filters'),
          scrollDirection: Axis.horizontal,
          child: Row(spacing: AppTokens.p8, children: chips),
        ),
      ],
    );
  }

  Widget _buildSelection(List<T> eligible) {
    final compact = TextButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 8),
    );
    final allSelected = eligible.every(
      (item) => _selectedIds.contains(item.id),
    );
    return Padding(
      padding: const EdgeInsets.only(top: AppTokens.p8),
      child: Wrap(
        alignment: WrapAlignment.end,
        children: [
          if (!_selecting)
            TextButton.icon(
              onPressed: () => setState(() => _selecting = true),
              icon: const Icon(Icons.checklist_rounded, size: 16),
              label: const Text('Selecionar várias'),
              style: compact,
            )
          else ...[
            TextButton(
              onPressed: () => setState(() {
                _selectedIds.clear();
                if (!allSelected) {
                  _selectedIds.addAll(eligible.map((item) => item.id));
                }
              }),
              style: compact,
              child: Text(allSelected ? 'Desmarcar todas' : 'Selecionar todas'),
            ),
            TextButton(
              onPressed: _stopSelecting,
              style: compact,
              child: const Text('Cancelar'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBody(
    bool desktop,
    FinancialAgendaData<T>? data,
    List<T> visible,
    List<T> selected,
  ) {
    if (data == null) {
      final error = _error;
      // O aviso de erro rola por conta própria e precisa de altura definida.
      return SliverFillRemaining(
        child: error == null
            ? const Center(child: CircularProgressIndicator(strokeWidth: 2.5))
            : ErrorState(
                message: error is ApiException
                    ? '$error'
                    : 'Não foi possível carregar os dados.',
                onRetry: _load,
              ),
      );
    }
    if (visible.isEmpty) {
      final first =
          data.items.isEmpty && _filter == 'open' && _categoryId == null
          ? widget.emptyBuilder(data.totalCount)
          : null;
      return SliverToBoxAdapter(child: first ?? _buildNoResults(data));
    }
    return FinancialAgendaView<T>(
      items: visible,
      isDesktop: desktop,
      expandedGroups: _expanded,
      onToggleGroup: (group) => setState(() {
        if (!_expanded.remove(group)) _expanded.add(group);
      }),
      isSelectionActive: _selecting,
      selectedIds: {for (final item in selected) item.id},
      onToggleSelect: (id) => setState(() {
        if (!_selectedIds.remove(id)) _selectedIds.add(id);
      }),
      onTapItem: (item) => widget.onOpen(item, _load),
      // Em lote, a ação é a da barra de seleção.
      quickActionLabel: _selecting ? null : widget.words.action,
      isQuickActionEnabled: widget.canAct,
      onQuickAction: (item) => widget.onAction(item, _load),
    );
  }

  /// Vazio pelo filtro: diz o que fazer, em vez de só "nenhum resultado".
  Widget _buildNoResults(FinancialAgendaData<T> data) {
    final allPaid =
        _filter == 'open' &&
        _query.isEmpty &&
        _categoryId == null &&
        (_settled ?? const []).isNotEmpty;
    final next =
        (data.items
                .where((item) => !item.isSettled && !item.isOverdue)
                .map((item) => item.dueDate)
                .where((due) => !_period.matches(due))
                .toList()
              ..sort())
            .firstOrNull;
    final words = widget.words;
    return FinancialEmptyPanel(
      icon: widget.categoryType == 'income'
          ? AppIcons.receivables
          : AppIcons.payables,
      title: allPaid
          ? 'Tudo quitado neste período'
          : 'Nenhuma ${words.singular} neste filtro',
      message: next != null && _query.isEmpty
          ? 'A próxima vence em ${formatDateBr(next)}.'
          : 'Ajuste o período, a situação ou a categoria para consultar outras contas.',
      action: _filter == 'all' && !_hasNarrowing
          ? null
          : OutlinedButton(
              onPressed: () => _clearFilters(filter: 'all'),
              child: const Text('Ver todas'),
            ),
    );
  }

  bool get _hasNarrowing =>
      _query.isNotEmpty ||
      _categoryId != null ||
      _period.type != FinancialPeriodType.all;
}

class _StaleNotice extends StatelessWidget {
  const _StaleNotice({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Material(
    borderRadius: BorderRadius.circular(AppTokens.r12),
    color: Theme.of(context).colorScheme.errorContainer,
    child: ListTile(
      leading: const AppIcon(AppIcons.alert),
      title: const Text('Dados possivelmente desatualizados'),
      trailing: TextButton(onPressed: onRetry, child: const Text('Atualizar')),
    ),
  );
}

/// Quanto falta, quanto já foi e o total do que está no período.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.words,
    required this.filter,
    required this.visible,
    required this.settled,
  });

  final FinancialAgendaWords words;
  final String filter;
  final List<FinancialItemView> visible;
  final List<FinancialItemView>? settled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final obscure =
        context.watch<PreferencesController?>()?.obscureValues ?? false;
    final awaiting = visible
        .where((item) => !item.isSettled && item.isAwaitingAmount)
        .length;
    final pending = visible
        .where((item) => !item.isSettled && !item.isAwaitingAmount)
        .fold(0, (sum, item) => sum + (item.pendingAmount?.cents ?? 0));
    final paid = [
      // Os quitados do período já vêm em [settled].
      ...visible.where((item) => settled == null || !item.isSettled),
      ...?settled,
    ].fold(0, (sum, item) => sum + (item.paidAmount?.cents ?? 0));

    // Sem a parte quitada, "já pago" mostraria só os parciais e enganaria.
    final showsPending = !{
      'paid',
      'cancelled',
      'awaiting_amount',
    }.contains(filter);
    final showsPaid = settled != null || filter == 'all' || filter == 'paid';
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    Widget figure(String label, int cents) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: muted),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: MoneyText(
            Money(cents),
            obscure: obscure,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
    final figures = [
      if (showsPending) figure(words.pending, pending),
      if (showsPaid) figure(words.settled, paid),
      if (showsPending && showsPaid) figure('Total', pending + paid),
    ];

    return Card(
      key: const ValueKey('agenda-summary'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.p16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (figures.isNotEmpty) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppTokens.p12,
                children: [for (final item in figures) Expanded(child: item)],
              ),
              if (showsPending && showsPaid && pending + paid > 0) ...[
                const SizedBox(height: AppTokens.p12),
                ExcludeSemantics(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox(
                      key: const ValueKey('agenda-progress'),
                      height: 8,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (paid > 0)
                            Expanded(
                              flex: _share(paid, pending + paid),
                              child: ColoredBox(
                                color: theme.brightness == Brightness.dark
                                    ? AppTokens.chartInDark
                                    : AppTokens.chartInLight,
                              ),
                            ),
                          if (pending > 0)
                            Expanded(
                              flex: 1000 - _share(paid, pending + paid),
                              child: ColoredBox(
                                color: scheme.surfaceContainerHighest,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppTokens.p8),
            ],
            Text(
              [
                visible.length == 1
                    ? '1 ${words.singular}'
                    : '${visible.length} ${words.plural}',
                if (awaiting > 0 && filter != 'awaiting_amount')
                  '$awaiting sem valor, fora da soma',
              ].join(' · '),
              style: muted,
            ),
          ],
        ),
      ),
    );
  }

  /// Fração da barra em milésimos, sempre visível nas duas pontas.
  static int _share(int part, int total) =>
      part <= 0 ? 0 : (part * 1000 ~/ total).clamp(5, 995);
}

class _BatchBar extends StatelessWidget {
  const _BatchBar({
    required this.total,
    required this.count,
    required this.onPay,
  });

  final int total;
  final int count;
  final VoidCallback onPay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final obscure =
        context.watch<PreferencesController?>()?.obscureValues ?? false;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Material(
          elevation: 8,
          shadowColor: Colors.black54,
          borderRadius: BorderRadius.circular(AppTokens.r16),
          color: theme.colorScheme.surfaceContainerHigh,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppTokens.p12,
              runSpacing: AppTokens.p8,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      count == 1 ? '1 selecionada' : '$count selecionadas',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    MoneyText(
                      Money(total),
                      obscure: obscure,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                FilledButton.icon(
                  onPressed: onPay,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                  icon: const Icon(Icons.playlist_add_check_rounded, size: 18),
                  label: Text('Pagar selecionadas ($count)'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
