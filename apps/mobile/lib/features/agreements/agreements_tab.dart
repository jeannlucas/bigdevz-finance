import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ui/app_icons.dart';
import '../../ui/financial/financial_agenda_page.dart';
import '../../ui/financial/financial_search_bar.dart';
import '../auth/auth_models.dart';
import 'agreement.dart';
import 'agreement_form_screen.dart';
import 'agreement_item_adapter.dart';
import 'agreement_modal.dart';
import 'agreements_repository.dart';

/// Parcelas a receber do espaço. O saldo só muda no recebimento.
class AgreementsTab extends StatelessWidget {
  const AgreementsTab({
    super.key,
    required this.space,
    this.initialFilter = 'open',
    this.initialPeriod,
  });

  final Space space;
  final String initialFilter;
  final FinancialPeriodSelection? initialPeriod;

  /// A API filtra cadastros; a tela mostra parcelas na mesma situação.
  static List<AgreementInstallmentItemAdapter> _installments(
    List<Agreement> agreements,
    String status,
  ) => [
    for (final agreement in agreements)
      for (final installment in agreement.installments)
        AgreementInstallmentItemAdapter(
          agreement: agreement,
          installment: installment,
        ),
  ].where((item) => item.matchesStatus(status)).toList();

  @override
  Widget build(BuildContext context) {
    final repository = context.read<AgreementsRepository>();

    void open(
      AgreementInstallmentItemAdapter item,
      Future<void> Function() refresh, {
      bool receiving = false,
    }) => showAgreementModal(
      context,
      space: space,
      agreementId: item.agreement.id,
      initialInstallmentId: receiving ? item.installment.id : null,
      onUpdated: refresh,
    );

    return FinancialAgendaPage<AgreementInstallmentItemAdapter>(
      spaceId: space.id,
      words: const FinancialAgendaWords(
        title: 'A receber',
        searchHint: 'Buscar por descrição ou cliente...',
        singular: 'conta a receber',
        plural: 'contas a receber',
        pending: 'Falta receber',
        settled: 'Já recebido',
        action: 'Receber',
      ),
      filters: const {
        'open': 'Em aberto',
        'overdue': 'Vencidas',
        'today': 'Hoje',
        'next_30_days': 'Próximos 30 dias',
        'paid': 'Recebidas',
        'all': 'Todas',
      },
      categoryType: 'income',
      initialFilter: initialFilter,
      initialPeriod: initialPeriod,
      load: (status, categoryId) async {
        final result = await repository.list(
          space.id,
          status: status,
          categoryId: categoryId,
        );
        return (
          items: _installments(result.items, status),
          totalCount: result.totalCount,
        );
      },
      loadSettled: (from, to, categoryId) async => _installments(
        (await repository.list(
          space.id,
          status: 'paid',
          categoryId: categoryId,
          dueFrom: from,
          dueTo: to,
        )).items,
        'paid',
      ),
      emptyBuilder: (totalCount) => totalCount != 0
          ? null
          : FinancialEmptyPanel(
              icon: AppIcons.receivables,
              title: 'Você ainda não tem contas a receber',
              message: 'Cadastre uma receita avulsa, parcelada ou recorrente para acompanhar os vencimentos.',
              action: FilledButton.tonal(
                onPressed: () => showAgreementFormModal(context, space: space),
                child: const Text('Cadastrar receita'),
              ),
            ),
      onOpen: open,
      onAction: (item, refresh) => open(item, refresh, receiving: true),
      canAct: (item) =>
          !item.isSettled &&
          (item.isAwaitingAmount || item.installment.remaining.cents > 0),
      actions: [
        FilledButton.tonalIcon(
          onPressed: () => showAgreementFormModal(context, space: space),
          style: compactActionStyle,
          icon: const AppIcon(AppIcons.add, size: 16),
          label: const Text('Nova conta a receber'),
        ),
      ],
    );
  }
}
