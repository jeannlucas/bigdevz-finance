import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/text_formatters.dart';
import '../../ui/app_icons.dart';
import '../../ui/app_tokens.dart';
import '../../ui/financial/financial_search_bar.dart';
import '../accounts/account.dart';
import '../accounts/accounts_repository.dart';
import '../auth/auth_models.dart';
import '../auth/session_controller.dart';
import '../categories/category_filter_chip.dart';
import '../settings/preferences_controller.dart';
import 'statement_details.dart';
import 'statement_entry.dart';
import 'statement_repository.dart';

class StatementTab extends StatefulWidget {
  const StatementTab({super.key, required this.space, this.initialPeriod});

  final Space space;
  final FinancialPeriodSelection? initialPeriod;

  @override
  State<StatementTab> createState() => _StatementTabState();
}

class _StatementTabState extends State<StatementTab> {
  bool _loading = true;
  int _loadVersion = 0;
  String? _error;
  List<StatementEntry> _entries = [];
  List<Account> _accounts = [];

  int? _selectedAccountId;
  _FlowFilter _flowFilter = _FlowFilter.all;
  String _query = '';
  int? _selectedCategoryId;
  late FinancialPeriodSelection _periodSelection;

  @override
  void initState() {
    super.initState();
    _periodSelection =
        widget.initialPeriod ?? FinancialPeriodSelection.currentMonth();
    _load();
  }

  int? _dataVersion;

  /// Recarrega quando algo é lançado fora desta tela, como no botão "Lançar".
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final version = Provider.of<SessionController?>(context)?.dataVersion;
    if (_dataVersion != null && version != _dataVersion) _load();
    _dataVersion = version;
  }

  @override
  void didUpdateWidget(covariant StatementTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.space.id != widget.space.id) {
      _selectedAccountId = null;
      _flowFilter = _FlowFilter.all;
      _query = '';
      _selectedCategoryId = null;
      _periodSelection =
          widget.initialPeriod ?? FinancialPeriodSelection.currentMonth();
      _load();
    }
  }

  Future<void> _load() async {
    final version = ++_loadVersion;
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final accountsRepo = context.read<AccountsRepository>();
      final statementRepo = context.read<StatementRepository>();

      final accountsFuture = accountsRepo.list(widget.space.id);
      final statementFuture = statementRepo.list(
        widget.space.id,
        accountId: _selectedAccountId,
        from: _periodSelection.startDate != null
            ? toApiDate(_periodSelection.startDate!)
            : null,
        to: _periodSelection.endDate != null
            ? toApiDate(_periodSelection.endDate!)
            : null,
        categoryId: _selectedCategoryId,
      );

      final results = await Future.wait([accountsFuture, statementFuture]);
      if (!mounted || version != _loadVersion) return;

      setState(() {
        _accounts = results[0] as List<Account>;
        _entries = results[1] as List<StatementEntry>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || version != _loadVersion) return;
      setState(() {
        _error = 'Não foi possível carregar o extrato.';
        _loading = false;
      });
    }
  }

  void _clearFilters() {
    setState(() {
      _periodSelection = FinancialPeriodSelection.currentMonth();
      _flowFilter = _FlowFilter.all;
      _query = '';
      _selectedAccountId = null;
      _selectedCategoryId = null;
    });
    _load();
  }

  bool get _hasActiveFilters =>
      !_periodSelection.isCurrentMonth() ||
      _flowFilter != _FlowFilter.all ||
      _query.isNotEmpty ||
      _selectedAccountId != null ||
      _selectedCategoryId != null;

  bool get _singleAccount => _selectedAccountId != null;

  /// Lançamentos que passam pela busca e pelo tipo, já carregados da API.
  List<StatementLine> get _visible {
    final words = normalizeSearchText(_query).split(' ');
    return StatementLine.merge(_entries).where((line) {
      final entry = line.entry;
      final flow = statementFlow(entry, singleAccount: _singleAccount);
      final matchesFlow = switch (_flowFilter) {
        _FlowFilter.all => true,
        _FlowFilter.inflow => flow == StatementFlow.inflow,
        _FlowFilter.outflow => flow == StatementFlow.outflow,
        _FlowFilter.transfer =>
          entry.transferId != null || entry.flow == StatementFlow.internal,
      };
      if (!matchesFlow) return false;
      final text = normalizeSearchText(
        [
          line.title,
          entry.typeLabel,
          entry.accountName,
          entry.category?.fullName ?? '',
          entry.amount.plain,
        ].join(' '),
      );
      return words.every(text.contains);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final obscure =
        context.watch<PreferencesController?>()?.obscureValues ?? false;
    final theme = Theme.of(context);
    final desktop = MediaQuery.sizeOf(context).width >= 840;
    final side = desktop ? AppTokens.p24 : AppTokens.p16;
    final lines = _visible;
    final days = <String, List<StatementLine>>{};
    for (final line in lines) {
      days.putIfAbsent(line.entry.effectiveDate, () => []).add(line);
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1280),
          child: RefreshIndicator(
            onRefresh: _load,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(side, 16, side, 16),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildTitle(theme),
                        const SizedBox(height: AppTokens.p12),
                        _buildFilters(theme, desktop),
                        if (_error == null && lines.isNotEmpty) ...[
                          const SizedBox(height: AppTokens.p16),
                          _Totals(
                            lines: lines,
                            singleAccount: _singleAccount,
                            obscure: obscure,
                          ),
                        ],
                        if (_entries.length >= StatementRepository.limit) ...[
                          const SizedBox(height: AppTokens.p8),
                          Text(
                            'Mostrando os ${StatementRepository.limit} '
                            'lançamentos mais recentes. Escolha um período '
                            'menor para ver o total completo.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (_loading && _entries.isEmpty)
                  const SliverFillRemaining(
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error != null)
                  SliverFillRemaining(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!),
                          const SizedBox(height: AppTokens.p12),
                          FilledButton.tonal(
                            onPressed: _load,
                            child: const Text('Tentar novamente'),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (lines.isEmpty)
                  SliverToBoxAdapter(
                    child: FinancialEmptyPanel(
                      icon: AppIcons.receipt,
                      title: _hasActiveFilters
                          ? 'Nenhum lançamento neste filtro'
                          : 'Nenhuma movimentação encontrada',
                      message: _hasActiveFilters
                          ? 'Mude a busca, o período, a categoria ou a conta.'
                          : 'Nada entrou nem saiu das contas neste período.',
                      action: _hasActiveFilters
                          ? OutlinedButton(
                              onPressed: _clearFilters,
                              child: const Text('Limpar filtros'),
                            )
                          : null,
                    ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    sliver: SliverList.separated(
                      itemCount: days.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(height: AppTokens.p16),
                      itemBuilder: (context, index) {
                        final day = days.entries.elementAt(index);
                        return _DayGroup(
                          date: day.key,
                          lines: day.value,
                          singleAccount: _singleAccount,
                          obscure: obscure,
                          onOpen: (line) => showStatementDetails(
                            context,
                            space: widget.space,
                            line: line,
                            obscure: obscure,
                          ),
                        );
                      },
                    ),
                  ),
                const SliverToBoxAdapter(
                  child: SizedBox(height: AppTokens.launchClearance),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTitle(ThemeData theme) => Row(
    children: [
      Text(
        'Extrato',
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      if (_loading && _entries.isNotEmpty) ...[
        const SizedBox(width: AppTokens.p8),
        const SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ],
    ],
  );

  Widget _buildFilters(ThemeData theme, bool desktop) {
    final period = FinancialPeriodBar(
      selection: _periodSelection,
      showOverdue: false,
      onChanged: (selection) {
        setState(() => _periodSelection = selection);
        _load();
      },
    );
    final search = CompactSearchField(
      query: _query,
      hintText: 'Buscar por nome, conta, categoria ou valor',
      onChanged: (text) => setState(() => _query = text),
    );
    final chips = [
      for (final option in _FlowFilter.values)
        ChoiceChip(
          label: Text(option.label),
          showCheckmark: false,
          selected: _flowFilter == option,
          onSelected: (_) => setState(() => _flowFilter = option),
        ),
      if (_accounts.length > 1) _buildAccountFilter(theme),
      CategoryFilterChip(
        spaceId: widget.space.id,
        selectedCategoryId: _selectedCategoryId,
        onChanged: (id) {
          setState(() => _selectedCategoryId = id);
          _load();
        },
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
        // Uma linha só: os filtros rolam para o lado em vez de empurrar a lista.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(spacing: AppTokens.p8, children: chips),
        ),
      ],
    );
  }

  Widget _buildAccountFilter(ThemeData theme) {
    final selected = _accounts
        .where((account) => account.id == _selectedAccountId)
        .firstOrNull;
    return MenuAnchor(
      menuChildren: [
        for (final account in [null, ..._accounts])
          MenuItemButton(
            onPressed: () {
              setState(() => _selectedAccountId = account?.id);
              _load();
            },
            child: Text(
              account == null
                  ? 'Todas as contas'
                  : toFinancialUpper(account.name),
            ),
          ),
      ],
      builder: (_, menu, _) => FilterChip(
        showCheckmark: false,
        selected: selected != null,
        avatar: const Icon(Icons.account_balance_wallet_outlined, size: 16),
        label: Text(
          selected == null
              ? 'Todas as contas'
              : toFinancialUpper(selected.name),
        ),
        onSelected: (_) => menu.isOpen ? menu.close() : menu.open(),
      ),
    );
  }
}

enum _FlowFilter {
  all('Tudo'),
  inflow('Entrou'),
  outflow('Saiu'),
  transfer('Transferências');

  const _FlowFilter(this.label);

  final String label;
}

String _signed(int cents, {required bool obscure}) {
  final sign = cents > 0
      ? '+ '
      : cents < 0
      ? '- '
      : '';
  return '$sign${obscure ? r'R$ ••••••••' : Money(cents.abs()).brl}';
}

/// Quanto entrou, saiu e sobrou no que está na lista.
class _Totals extends StatelessWidget {
  const _Totals({
    required this.lines,
    required this.singleAccount,
    required this.obscure,
  });

  final List<StatementLine> lines;
  final bool singleAccount;
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totals = statementTotals(
      lines.map((line) => line.entry),
      singleAccount: singleAccount,
    );
    Widget figure(String label, String value, {bool alert = false}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: alert ? theme.colorScheme.error : null,
              ),
            ),
          ),
        ],
      ),
    );
    String plain(int cents) => obscure ? r'R$ ••••••••' : Money(cents).brl;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.p16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                figure('Entrou', plain(totals.inflow)),
                const SizedBox(width: AppTokens.p12),
                figure('Saiu', plain(totals.outflow)),
                const SizedBox(width: AppTokens.p12),
                figure(
                  'Sobrou',
                  obscure
                      ? r'R$ ••••••••'
                      : _signed(totals.net, obscure: false),
                  alert: !obscure && totals.net < 0,
                ),
              ],
            ),
            if (lines.any((line) => line.destination != null)) ...[
              const SizedBox(height: AppTokens.p8),
              Text(
                'Transferências entre suas contas não entram na soma.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Os lançamentos de um dia, com o resultado dele no cabeçalho.
class _DayGroup extends StatelessWidget {
  const _DayGroup({
    required this.date,
    required this.lines,
    required this.singleAccount,
    required this.obscure,
    required this.onOpen,
  });

  final String date;
  final List<StatementLine> lines;
  final bool singleAccount;
  final bool obscure;
  final ValueChanged<StatementLine> onOpen;

  String get _label {
    final day = parseApiDate(date);
    final prefix = switch (daysFromToday(day)) {
      0 => 'Hoje',
      -1 => 'Ontem',
      _ => null,
    };
    if (prefix == null) return formatLongDate(day);
    return '$prefix, ${day.day} de ${monthName(day.month)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final net = statementTotals(
      lines.map((line) => line.entry),
      singleAccount: singleAccount,
    ).net;
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _label[0].toUpperCase() + _label.substring(1),
                  style: style,
                ),
              ),
              // Com um lançamento só, o total repetiria o valor da linha.
              if (lines.length > 1 && net != 0)
                Text(_signed(net, obscure: obscure), style: style),
            ],
          ),
        ),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (index, line) in lines.indexed) ...[
                if (index > 0) const Divider(height: 1, indent: 64),
                _LineTile(
                  line: line,
                  obscure: obscure,
                  onTap: () => onOpen(line),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _LineTile extends StatelessWidget {
  const _LineTile({
    required this.line,
    required this.obscure,
    required this.onTap,
  });

  final StatementLine line;
  final bool obscure;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final entry = line.entry;
    final moved = line.destination != null;
    final credit = entry.direction.isCredit;
    final category = entry.category;
    final value = moved
        ? (obscure ? r'R$ ••••••••' : entry.amount.brl)
        : _signed(entry.rawAmountCents, obscure: obscure);
    final incomeColor = theme.brightness == Brightness.dark
        ? AppTokens.chartInDark
        : AppTokens.income;
    final color = category?.colorValue ?? scheme.primary;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: 0.12),
              child: entry.transferId == null && category != null
                  ? Icon(category.iconData, size: 18, color: color)
                  : AppIcon(
                      entry.transferId != null
                          ? AppIcons.transfer
                          : credit
                          ? AppIcons.moneyIn
                          : AppIcons.moneyOut,
                      size: 18,
                      color: color,
                    ),
            ),
            const SizedBox(width: AppTokens.p12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    toFinancialUpper(line.title),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    [
                      if (moved || entry.isReversal) entry.typeLabel,
                      if (!moved) toFinancialUpper(entry.accountName),
                      if (category != null) category.name,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppTokens.p12),
            Text(
              value,
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w700,
                color: moved
                    ? scheme.onSurfaceVariant
                    : credit
                    ? incomeColor
                    : scheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
