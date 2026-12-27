import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/api_client.dart';
import '../../../core/dates.dart';
import '../../../core/money.dart';
import '../../../core/text_formatters.dart';
import '../../../ui/app_tokens.dart';
import '../../auth/session_controller.dart';
import '../data/pluggy_models.dart';
import '../data/pluggy_repository.dart';
import 'pluggy_decision_dialog.dart';

/// Fila do que chegou do banco: a pessoa confirma, corrige ou ignora cada item.
class PluggyInboxScreen extends StatefulWidget {
  const PluggyInboxScreen({
    super.key,
    required this.apiClient,
    required this.spaceId,
  });

  final ApiClient apiClient;
  final int spaceId;

  @override
  State<PluggyInboxScreen> createState() => _PluggyInboxScreenState();
}

class _PluggyInboxScreenState extends State<PluggyInboxScreen> {
  /// Múltiplo de 2 e de 3: a última linha da grade sai completa.
  static const _pageSize = 60;
  static const _maxItems = 480;
  static const _toCheck = 'to_check=1';

  late final PluggyRepository _repo = PluggyRepository(widget.apiClient);
  String _filter = _toCheck;
  int _limit = _pageSize;

  /// Banco escolhido; nulo mostra todos.
  int? _accountId;
  bool _loading = true;
  int? _busyId;
  String? _error;
  PluggyInbox? _inbox;

  /// Respostas atrasadas de um filtro anterior são descartadas.
  int _ticket = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ticket = ++_ticket;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final inbox = await _repo.fetchInbox(
        widget.spaceId,
        filter: _filter,
        limit: _limit,
        accountId: _accountId,
      );
      if (!mounted || ticket != _ticket) return;
      setState(() {
        _inbox = inbox;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || ticket != _ticket) return;
      setState(() {
        _error = _message(error, 'Não foi possível carregar os movimentos.');
        _loading = false;
      });
    }
  }

  String _message(Object error, String fallback) =>
      error is ApiException ? error.message : fallback;

  void _show(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _run(
    PluggyImportedTxItem tx,
    Future<void> Function() action,
    String success,
  ) async {
    setState(() => _busyId = tx.id);
    try {
      await action();
      if (!mounted) return;
      _show(success);
      // Saldo e avisos das outras telas dependem do que foi confirmado.
      Provider.of<SessionController?>(context, listen: false)?.dataChanged();
      await _load();
    } catch (error) {
      if (mounted) _show(_message(error, 'Não foi possível salvar.'));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _decide(PluggyImportedTxItem tx) async {
    final decision = await showPluggyDecisionDialog(
      context,
      repository: _repo,
      spaceId: widget.spaceId,
      transaction: tx,
    );
    if (decision == null || !mounted) return;
    final target = decision.target;
    await _run(
      tx,
      () => target != null
          ? _repo.settle(widget.spaceId, tx.id, target)
          : _repo.createMovement(
              widget.spaceId,
              tx.id,
              name: decision.name,
              categoryId: decision.categoryId,
            ),
      target != null ? 'Conta baixada.' : 'Lançamento criado.',
    );
  }

  void _select(String filter) {
    if (filter == _filter) return;
    _filter = filter;
    _limit = _pageSize;
    _load();
  }

  /// Tocar de novo no banco escolhido volta a mostrar todos.
  void _selectAccount(int? accountId) {
    _accountId = accountId == _accountId ? null : accountId;
    _limit = _pageSize;
    _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Conferir com o banco'),
      actions: [
        IconButton(
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh),
          tooltip: 'Atualizar',
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1280),
        child: LayoutBuilder(
          builder: (context, constraints) => _body(
            context,
            columns: switch (constraints.maxWidth) {
              >= 1000 => 3,
              >= 660 => 2,
              _ => 1,
            },
          ),
        ),
      ),
    ),
  );

  Widget _body(BuildContext context, {required int columns}) {
    final theme = Theme.of(context);
    final inbox = _inbox;
    final error = _error;
    if (inbox == null) {
      if (error == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error, textAlign: TextAlign.center),
            const SizedBox(height: AppTokens.p12),
            OutlinedButton(
              onPressed: _load,
              child: const Text('Tentar de novo'),
            ),
          ],
        ),
      );
    }

    final (:summary, :items, :balances, :total) = inbox;
    final selected = balances
        .where((balance) => balance.accountId == _accountId)
        .firstOrNull;
    final toCheck = _accountId == null
        ? summary['to_check_count'] ?? 0
        : selected?.toCheck ?? 0;
    final idle = _busyId == null && !_loading;
    final cards = summary['card_count'] ?? 0;
    final review = summary['review_count'] ?? 0;
    final filters = [
      (_toCheck, 'Para conferir ($toCheck)'),
      if (cards > 0 || _filter == 'cards=1') ('cards=1', 'Cartão ($cards)'),
      if (review > 0 || _filter == 'status=review')
        ('status=review', 'Em revisão ($review)'),
      ('status=reconciled', 'Conferidos'),
      ('status=ignored', 'Ignorados'),
    ];

    final header = <Widget>[
      // Altura fixa: a tela não pula a cada atualização.
      SizedBox(
        height: 4,
        child: _loading ? const LinearProgressIndicator() : null,
      ),
      if (balances.isNotEmpty) ...[
        if (balances.length > 1)
          Row(
            children: [
              Expanded(
                child: Text(
                  selected == null
                      ? 'Toque em um banco para ver só ele.'
                      : 'Mostrando só ${toFinancialUpper(selected.accountName)}.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (_accountId != null)
                TextButton(
                  onPressed: idle ? () => _selectAccount(null) : null,
                  child: const Text('Ver todos'),
                ),
            ],
          ),
        _BankCards(
          balances: balances,
          columns: columns,
          selectedId: _accountId,
          onSelect: balances.length > 1 && idle ? _selectAccount : null,
        ),
      ],
      Wrap(
        spacing: AppTokens.p8,
        runSpacing: AppTokens.p8,
        children: [
          for (final (value, label) in filters)
            ChoiceChip(
              label: Text(label),
              selected: _filter == value,
              onSelected: _busyId == null ? (_) => _select(value) : null,
            ),
        ],
      ),
      if (error != null)
        Text(error, style: TextStyle(color: theme.colorScheme.error)),
      if (_filter == 'cards=1')
        const Text('A conferência das compras no cartão ainda não está pronta.')
      else if (_filter == 'status=review')
        const Text(
          'Ainda não confirmados pelo banco ou em outra moeda. '
          'Não entram no saldo.',
        ),
      if (items.isEmpty)
        _filter == _toCheck
            ? _AllDone(bank: selected?.accountName)
            : const Padding(
                padding: EdgeInsets.all(AppTokens.p24),
                child: Text('Nada por aqui.', textAlign: TextAlign.center),
              ),
    ];
    final hasMore = total > items.length && _limit < _maxItems;

    final names = {
      for (final balance in balances) balance.accountId: balance.accountName,
    };
    final rows = (items.length / columns).ceil();

    return ListView.separated(
      padding: const EdgeInsets.all(AppTokens.p16),
      itemCount: header.length + rows + (hasMore ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: AppTokens.p12),
      itemBuilder: (context, index) {
        if (index < header.length) return header[index];
        final row = index - header.length;
        if (row == rows) {
          return Center(
            child: OutlinedButton(
              onPressed: _loading
                  ? null
                  : () {
                      _limit += _pageSize;
                      _load();
                    },
              child: Text('Mostrar mais (faltam ${total - items.length})'),
            ),
          );
        }
        final line = items.skip(row * columns).take(columns);
        return _GridRow(
          columns: columns,
          children: [
            for (final tx in line)
              _movement(
                tx,
                dense: columns == 1,
                // Com um banco só, ou já escolhido, o nome seria repetição.
                bank: balances.length > 1 && _accountId == null
                    ? names[tx.accountId]
                    : null,
              ),
          ],
        );
      },
    );
  }

  Widget _movement(
    PluggyImportedTxItem tx, {
    required bool dense,
    String? bank,
  }) {
    final suggestion = tx.suggestion;
    final idle = _busyId == null && !_loading;
    return _MovementCard(
      key: ValueKey(tx.id),
      transaction: tx,
      bank: bank,
      dense: dense,
      busy: _busyId == tx.id,
      actions: _filter != _toCheck
          ? null
          : (
              onConfirm: !idle
                  ? null
                  : suggestion == null
                  ? () => _decide(tx)
                  : () => _run(
                      tx,
                      () => _repo.settle(widget.spaceId, tx.id, suggestion),
                      suggestion.type == 'movement'
                          ? 'Conferido, sem lançar de novo.'
                          : 'Conta baixada.',
                    ),
              onOther: idle ? () => _decide(tx) : null,
              onIgnore: idle
                  ? () => _run(
                      tx,
                      () => _repo.ignoreTransaction(widget.spaceId, tx.id),
                      'Movimento ignorado.',
                    )
                  : null,
            ),
    );
  }
}

/// Uma linha da grade, com cartões da mesma altura.
class _GridRow extends StatelessWidget {
  const _GridRow({required this.columns, required this.children});

  final int columns;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => columns == 1
      ? children.single
      : IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var column = 0; column < columns; column++) ...[
                if (column > 0) const SizedBox(width: AppTokens.p12),
                Expanded(
                  child: column < children.length
                      ? children[column]
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        );
}

typedef _MovementActions = ({
  VoidCallback? onConfirm,
  VoidCallback? onOther,
  VoidCallback? onIgnore,
});

class _MovementCard extends StatelessWidget {
  const _MovementCard({
    super.key,
    required this.transaction,
    required this.bank,
    required this.dense,
    required this.busy,
    required this.actions,
  });

  final PluggyImportedTxItem transaction;

  /// Conta de onde veio, quando há mais de uma na lista.
  final String? bank;

  /// Lista de uma coluna, no celular: menos espaço entre as partes.
  final bool dense;
  final bool busy;

  /// Nulo quando o item não está na fila de conferência.
  final _MovementActions? actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final tx = transaction;
    final name = tx.counterpartyName;
    final suggestion = tx.suggestion;
    final actions = this.actions;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: EdgeInsets.all(dense ? AppTokens.p12 : AppTokens.p16),
        child: Column(
          // Na grade, os botões ficam alinhados na base dos cartões.
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        toFinancialUpper(name ?? tx.description),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppTokens.p12),
                    Text(
                      '${tx.isCredit ? '+' : '-'} ${Money(tx.amountCents.abs()).brl}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: tx.isCredit
                            ? (dark ? AppTokens.chartInDark : AppTokens.income)
                            : theme.colorScheme.onSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (tx.postedAt.length >= 10)
                      formatDateBr(tx.postedAt.substring(0, 10)),
                    ?tx.paymentMethod,
                    if (name != null && tx.description.isNotEmpty)
                      tx.description,
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
                if (bank != null) Text(toFinancialUpper(bank!), style: muted),
                if (actions != null) ...[
                  SizedBox(height: dense ? AppTokens.p4 : AppTokens.p12),
                  Text(_question(suggestion)),
                  SizedBox(height: dense ? AppTokens.p4 : AppTokens.p12),
                ],
              ],
            ),
            if (actions != null)
              if (busy)
                const Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                Wrap(
                  spacing: AppTokens.p8,
                  runSpacing: AppTokens.p8,
                  children: [
                    FilledButton(
                      style: _compact,
                      onPressed: actions.onConfirm,
                      child: Text(switch (suggestion?.type) {
                        null => 'Lançar',
                        'movement' => 'É o mesmo',
                        _ => 'Confirmar',
                      }),
                    ),
                    if (suggestion != null)
                      OutlinedButton(
                        style: _compact,
                        onPressed: actions.onOther,
                        child: const Text('É outra coisa'),
                      ),
                    TextButton(
                      style: _compact,
                      onPressed: actions.onIgnore,
                      child: const Text('Ignorar'),
                    ),
                  ],
                ),
          ],
        ),
      ),
    );
  }

  static const _compact = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, 44)),
  );

  static String _question(PluggyTarget? target) {
    if (target == null) return 'Ainda não está no Finance.';
    final date = formatDayMonth(target.dueDate);
    final title = toFinancialUpper(target.title);
    return switch (target.type) {
      'movement' => 'Parece repetido: $title já foi lançado em $date.',
      'payable' => 'Parece o pagamento de $title, que vence em $date.',
      _ => 'Parece o recebimento de $title, que vence em $date.',
    };
  }
}

/// Um cartão por banco: quanto falta conferir e o saldo de cada lado.
class _BankCards extends StatelessWidget {
  const _BankCards({
    required this.balances,
    required this.columns,
    required this.selectedId,
    required this.onSelect,
  });

  final List<PluggyBalance> balances;
  final int columns;
  final int? selectedId;

  /// Nulo quando não há o que escolher.
  final ValueChanged<int>? onSelect;

  Widget _card(PluggyBalance balance) => _BankCard(
    key: ValueKey('bank-${balance.accountId}'),
    balance: balance,
    selected: balance.accountId == selectedId,
    onTap: onSelect == null ? null : () => onSelect!(balance.accountId),
  );

  @override
  Widget build(BuildContext context) {
    if (balances.length == 1) return _card(balances.single);
    if (columns == 1) {
      // No celular os bancos correm para o lado e não empurram a lista.
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, balance) in balances.indexed) ...[
                if (index > 0) const SizedBox(width: AppTokens.p8),
                SizedBox(width: 280, child: _card(balance)),
              ],
            ],
          ),
        ),
      );
    }
    return Column(
      children: [
        for (var start = 0; start < balances.length; start += columns) ...[
          if (start > 0) const SizedBox(height: AppTokens.p12),
          _GridRow(
            columns: columns,
            children: [
              for (final balance in balances.skip(start).take(columns))
                _card(balance),
            ],
          ),
        ],
      ],
    );
  }
}

class _BankCard extends StatelessWidget {
  const _BankCard({
    super.key,
    required this.balance,
    required this.selected,
    required this.onTap,
  });

  final PluggyBalance balance;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bank = balance.bank;
    final difference = balance.differenceCents;
    Widget figure(String label, Money value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        Text(
          value.brl,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );

    return Semantics(
      button: onTap != null,
      selected: selected,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        color: selected
            ? scheme.primaryContainer.withValues(alpha: 0.35)
            : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppTokens.p16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  toFinancialUpper(balance.accountName),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  balance.toCheck == 0
                      ? 'Nada para conferir'
                      : '${balance.toCheck} para conferir',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: balance.toCheck == 0
                        ? scheme.onSurfaceVariant
                        : scheme.primary,
                  ),
                ),
                const SizedBox(height: AppTokens.p8),
                Wrap(
                  spacing: AppTokens.p16,
                  runSpacing: AppTokens.p8,
                  children: [
                    if (bank != null) figure('No banco', bank),
                    figure('No Finance', balance.finance),
                    if (difference == 0)
                      const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_circle,
                            size: 20,
                            color: AppTokens.income,
                          ),
                          SizedBox(width: 6),
                          Text('Saldos iguais'),
                        ],
                      )
                    else if (difference != null)
                      figure('Diferença', Money(difference)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AllDone extends StatelessWidget {
  const _AllDone({this.bank});

  /// Banco escolhido, quando a lista não é de todos.
  final String? bank;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40),
    child: Column(
      children: [
        const Icon(Icons.check_circle, color: AppTokens.income, size: 48),
        const SizedBox(height: AppTokens.p12),
        Text(
          'Tudo certo',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: AppTokens.p4),
        Text(
          bank == null
              ? 'Nenhum movimento do banco para conferir.'
              : 'Nenhum movimento de ${toFinancialUpper(bank!)} para conferir.',
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}
