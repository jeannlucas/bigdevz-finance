import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ui/app_icons.dart';
import '../../ui/financial/financial_agenda_page.dart';
import '../../ui/financial/financial_search_bar.dart';
import '../../ui/theme.dart';
import '../auth/auth_models.dart';
import '../auth/session_controller.dart';
import 'batch_payable_modal.dart';
import 'cards_screen.dart';
import 'payable_creations.dart';
import 'payable_form_screen.dart';
import 'payable_item_adapter.dart';
import 'payable_modal.dart';
import 'payables_repository.dart';
import 'pending_creation_card.dart';

/// Obrigações a pagar do espaço, com filtro por situação. Cadastrar não
/// altera saldo: só pagamentos movimentam contas.
class PayablesTab extends StatefulWidget {
  const PayablesTab({
    super.key,
    required this.space,
    this.initialFilter = 'open',
    this.initialPeriod,
  });

  final Space space;
  final String initialFilter;
  final FinancialPeriodSelection? initialPeriod;

  @override
  State<PayablesTab> createState() => _PayablesTabState();
}

class _PayablesTabState extends State<PayablesTab> {
  PendingCreation? _pending;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPending());
  }

  /// Cadastro sem confirmação deste usuário e espaço; não bloqueia pagamentos.
  Future<void> _loadPending() async {
    final user = context.read<SessionController>().user;
    final pending = user == null
        ? null
        : await context.read<PayableCreations>().pending(
            user.id,
            widget.space.id,
          );
    if (mounted) setState(() => _pending = pending);
  }

  Future<List<PayableItemAdapter>> _list(
    String status,
    int? categoryId, {
    DateTime? from,
    DateTime? to,
  }) async => (await context.read<PayablesRepository>().list(
    widget.space.id,
    status: status,
    categoryId: categoryId,
    dueFrom: from,
    dueTo: to,
  )).map(PayableItemAdapter.new).toList();

  @override
  Widget build(BuildContext context) {
    final space = widget.space;
    final pending = _pending;

    void open(
      PayableItemAdapter item,
      Future<void> Function() refresh, {
      bool paying = false,
    }) => showPayableModal(
      context,
      space: space,
      payableId: item.id,
      initialPaying: paying,
      onUpdated: refresh,
    );

    return FinancialAgendaPage<PayableItemAdapter>(
      spaceId: space.id,
      words: const FinancialAgendaWords(
        title: 'A pagar',
        searchHint: 'Buscar por descrição ou favorecido...',
        singular: 'conta a pagar',
        plural: 'contas a pagar',
        pending: 'Falta pagar',
        settled: 'Já pago',
        action: 'Pagar',
      ),
      filters: const {
        'open': 'Em aberto',
        'overdue': 'Vencidas',
        'next_30_days': 'Próximos 30 dias',
        'awaiting_amount': 'Valor a informar',
        'paid': 'Pagas',
        'cancelled': 'Canceladas',
        'all': 'Todas',
      },
      hiddenFilters: const {'next_30_days'},
      categoryType: 'expense',
      initialFilter: widget.initialFilter,
      initialPeriod: widget.initialPeriod,
      load: (status, categoryId) async =>
          (items: await _list(status, categoryId), totalCount: null),
      loadSettled: (from, to, categoryId) async => [
        for (final item in await _list('paid', categoryId, from: from, to: to))
          if (item.isSettled) item,
      ],
      emptyBuilder: (_) => null,
      onOpen: open,
      onAction: (item, refresh) => open(item, refresh, paying: true),
      canAct: (item) => item.payable.canPay,
      onPayBatch: (items, onCompleted) => showBatchPayableModal(
        context,
        space: space,
        payables: [for (final item in items) item.payable],
        onCompleted: onCompleted,
      ),
      banner: pending == null
          ? null
          : PendingCreationCard(
              key: ValueKey(pending.idempotencyKey),
              pending: pending,
              onSettled: (outcome) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(outcome.message)));
                setState(() => _pending = null);
                context.read<SessionController>().dataChanged();
              },
            ),
      actions: [
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context).push(
            spaceRoute(
              isPf: space.isPf,
              child: CardsScreen(space: space),
            ),
          ),
          style: compactActionStyle,
          icon: const AppIcon(AppIcons.card, size: 16),
          label: const Text('Cartões e recorrências'),
        ),
        FilledButton.tonalIcon(
          onPressed: () => showPayableFormModal(context, space: space),
          style: compactActionStyle,
          icon: const AppIcon(AppIcons.add, size: 16),
          label: const Text('Nova conta a pagar'),
        ),
      ],
    );
  }
}
