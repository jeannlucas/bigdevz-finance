import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/text_formatters.dart';
import '../../ui/app_tokens.dart';
import '../../ui/date_field.dart';
import '../../ui/draft_guard.dart';
import '../accounts/account.dart';
import '../accounts/accounts_repository.dart';
import '../accounts/last_used_account.dart';
import '../agreements/agreements_repository.dart';
import '../auth/auth_models.dart';
import '../auth/session_controller.dart';
import '../categories/category_picker_field.dart';
import 'payables_repository.dart';

/// Abre o fluxo de "Registrar despesa paga" (compra no débito em confirmação única).
Future<void> showDirectExpenseModal(
  BuildContext context, {
  required Space space,
  int? preselectedAccountId,
}) => _showDirectEntryModal(context, _expense, space, preselectedAccountId);

/// Abre o fluxo de "Registrar receita recebida": cadastra e recebe de uma vez.
Future<void> showDirectIncomeModal(
  BuildContext context, {
  required Space space,
  int? preselectedAccountId,
}) => _showDirectEntryModal(context, _income, space, preselectedAccountId);

/// Textos e cores que diferenciam despesa paga de receita recebida.
typedef _DirectEntry = ({
  bool isIncome,
  Color color,
  IconData icon,
  String title,
  String subtitle,
  String accountLabel,
  String amountLabel,
  String amountError,
  String descriptionLabel,
  String descriptionHint,
  String dateLabel,
  String confirmLabel,
});

const _DirectEntry _expense = (
  isIncome: false,
  color: AppTokens.expense,
  icon: Icons.shopping_bag_rounded,
  title: 'Registrar Despesa Paga',
  subtitle: 'O valor sai da conta ao confirmar',
  accountLabel: 'Conta de Origem *',
  amountLabel: 'Valor Pago *',
  amountError: 'Informe o valor da despesa.',
  descriptionLabel: 'Descrição da Despesa *',
  descriptionHint: 'Ex: Almoço com cliente, Combustível...',
  dateLabel: 'Data do Pagamento',
  confirmLabel: 'Confirmar Despesa Paga',
);

const _DirectEntry _income = (
  isIncome: true,
  color: AppTokens.income,
  icon: Icons.savings_rounded,
  title: 'Registrar Receita Recebida',
  subtitle: 'O valor entra na conta ao confirmar',
  accountLabel: 'Conta de Destino *',
  amountLabel: 'Valor Recebido *',
  amountError: 'Informe o valor da receita.',
  descriptionLabel: 'Descrição da Receita *',
  descriptionHint: 'Ex: Venda avulsa, Reembolso...',
  dateLabel: 'Data do Recebimento',
  confirmLabel: 'Confirmar Receita Recebida',
);

Future<void> _showDirectEntryModal(
  BuildContext context,
  _DirectEntry entry,
  Space space,
  int? preselectedAccountId,
) {
  final isDesktop = MediaQuery.sizeOf(context).width >= 640;
  if (isDesktop) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.r20),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540, maxHeight: 680),
          child: _DirectEntryContent(
            entry: entry,
            space: space,
            preselectedAccountId: preselectedAccountId,
          ),
        ),
      ),
    );
  } else {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTokens.r24),
        ),
      ),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.9,
          ),
          child: _DirectEntryContent(
            entry: entry,
            space: space,
            preselectedAccountId: preselectedAccountId,
          ),
        ),
      ),
    );
  }
}

class _DirectEntryContent extends StatefulWidget {
  const _DirectEntryContent({
    required this.entry,
    required this.space,
    this.preselectedAccountId,
  });

  final _DirectEntry entry;
  final Space space;
  final int? preselectedAccountId;

  @override
  State<_DirectEntryContent> createState() => _DirectEntryContentState();
}

class _DirectEntryContentState extends State<_DirectEntryContent> {
  final _formKey = GlobalKey<FormState>();
  final _descriptionCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _amountFocus = FocusNode();
  final _descriptionFocus = FocusNode();
  DateTime _date = DateUtils.dateOnly(DateTime.now());
  int? _selectedAccountId;
  int? _selectedCategoryId;

  List<Account> _accounts = [];
  bool _loadingAccounts = true;
  bool _saving = false;
  String? _error;

  /// Chave do conteúdo enviado sem resposta: repetir o mesmo lançamento não
  /// duplica dinheiro. Conteúdo novo ou resposta da API pedem chave nova.
  ({String content, String key})? _attempt;

  _DirectEntry get _entry => widget.entry;
  AccountUse get _use =>
      _entry.isIncome ? AccountUse.receipt : AccountUse.payment;

  @override
  void initState() {
    super.initState();
    _selectedAccountId = widget.preselectedAccountId;
    _loadAccounts();
  }

  @override
  void dispose() {
    _descriptionCtrl.dispose();
    _amountCtrl.dispose();
    _amountFocus.dispose();
    _descriptionFocus.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    try {
      final repo = context.read<AccountsRepository>();
      final list = await repo.list(widget.space.id);
      final active = list.where((a) => !a.isArchived).toList();
      if (!mounted) return;
      final suggested = await LastUsedAccount.suggest(
        context,
        widget.space.id,
        _use,
        active,
      );
      if (mounted) {
        setState(() {
          _accounts = active;
          _selectedAccountId ??=
              suggested ?? (active.length == 1 ? active.single.id : null);
          _loadingAccounts = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Erro ao carregar contas.';
          _loadingAccounts = false;
        });
      }
    }
  }

  /// Enter: vai ao próximo campo vazio ou confirma.
  void _onEnter() {
    if (_amountCtrl.text.trim().isEmpty) {
      _amountFocus.requestFocus();
    } else if (_descriptionCtrl.text.trim().isEmpty) {
      _descriptionFocus.requestFocus();
    } else {
      _submit();
    }
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final accountId = _selectedAccountId!;
    final amount = Money.fromInput(_amountCtrl.text)!;
    final description = _descriptionCtrl.text.trim();
    final date = toApiDate(_date);

    final content =
        '$accountId|${amount.cents}|$date|$_selectedCategoryId|$description';
    if (_attempt?.content != content) {
      _attempt = (content: content, key: _newKey());
    }
    final key = _attempt!.key;

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_entry.isIncome) {
        await context.read<AgreementsRepository>().registerDirectIncome(
          widget.space.id,
          accountId: accountId,
          amount: amount,
          receivedOn: date,
          description: description,
          categoryId: _selectedCategoryId,
          idempotencyKey: key,
        );
      } else {
        await context.read<PayablesRepository>().registerDirectExpense(
          widget.space.id,
          accountId: accountId,
          amount: amount,
          date: date,
          description: description,
          categoryId: _selectedCategoryId,
          idempotencyKey: key,
        );
      }
    } catch (error) {
      if (!mounted) return;
      final status = error is ApiException ? error.status : null;
      final uncertain = status == null || status >= 500;
      if (!uncertain) _attempt = null;
      setState(() {
        _saving = false;
        _error = error is ApiException
            ? error.message
            : 'Não foi possível concluir o lançamento.';
        if (uncertain) {
          _error =
              '$_error Pode ter sido registrado: confirme de novo sem mudar '
              'os dados (não duplica) ou confira o Extrato.';
        }
      });
      return;
    }

    if (!mounted) return;
    LastUsedAccount.remember(context, widget.space.id, _use, accountId);
    context.read<SessionController>().dataChanged();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _entry.isIncome
              ? 'Receita recebida de ${amount.brl} registrada com sucesso!'
              : 'Despesa paga de ${amount.brl} registrada com sucesso!',
        ),
      ),
    );
    Navigator.of(context).pop();
  }

  static String _newKey() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (_loadingAccounts) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: CircularProgressIndicator(),
        ),
      );
    }

    return DraftGuard(
      isDirty: () =>
          _amountCtrl.text.isNotEmpty || _descriptionCtrl.text.isNotEmpty,
      child: Form(
        key: _formKey,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(AppTokens.p20),
          children: [
            // Cabeçalho
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _entry.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppTokens.r10),
                  ),
                  alignment: Alignment.center,
                  child: Icon(_entry.icon, color: _entry.color, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _entry.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _entry.subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'Fechar',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
            const SizedBox(height: 16),

            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(AppTokens.r8),
                ),
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: theme.colorScheme.onErrorContainer,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ],

            // 1. Conta de Origem (Visível com saldo disponível)
            DropdownButtonFormField<int>(
              isExpanded: true,
              initialValue: _selectedAccountId,
              hint: const Text('Selecione uma conta'),
              decoration: InputDecoration(
                labelText: _entry.accountLabel,
                prefixIcon: const Icon(Icons.account_balance_rounded, size: 20),
              ),
              items: [
                for (final acc in _accounts)
                  DropdownMenuItem<int>(
                    value: acc.id,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            toFinancialUpper(acc.name),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Saldo: ${acc.balance.brl}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: acc.balance.cents >= 0
                                ? AppTokens.income
                                : AppTokens.expense,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              onChanged: (val) => setState(() => _selectedAccountId = val),
              validator: (v) => v == null ? 'Selecione uma conta.' : null,
            ),
            const SizedBox(height: 14),

            // 2. Valor
            TextFormField(
              controller: _amountCtrl,
              focusNode: _amountFocus,
              autofocus: true,
              onFieldSubmitted: (_) => _onEnter(),
              decoration: InputDecoration(
                labelText: _entry.amountLabel,
                prefixText: r'R$ ',
              ),
              keyboardType: TextInputType.number,
              inputFormatters: [MoneyInputFormatter()],
              validator: (v) {
                final m = Money.fromInput(v ?? '');
                if (m == null || m.isZero) return _entry.amountError;
                return null;
              },
            ),
            const SizedBox(height: 14),

            // 3. Descrição
            TextFormField(
              controller: _descriptionCtrl,
              focusNode: _descriptionFocus,
              maxLength: 120,
              onFieldSubmitted: (_) => _onEnter(),
              inputFormatters: const [UpperCaseTextFormatter()],
              decoration: InputDecoration(
                labelText: _entry.descriptionLabel,
                hintText: _entry.descriptionHint,
                counterText: '',
                prefixIcon: const Icon(Icons.description_outlined, size: 20),
              ),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Informe a descrição.' : null,
            ),
            const SizedBox(height: 14),

            // 4. Categoria (com subcategorias suportadas)
            CategoryPickerField(
              spaceId: widget.space.id,
              type: _entry.isIncome ? 'income' : 'expense',
              selectedCategoryId: _selectedCategoryId,
              onChanged: (catId) => setState(() => _selectedCategoryId = catId),
            ),
            const SizedBox(height: 14),

            // 5. Data da despesa
            DateField(
              label: _entry.dateLabel,
              value: _date,
              lastDate: DateUtils.dateOnly(DateTime.now()),
              onChanged: (d) => setState(() => _date = d),
            ),
            const SizedBox(height: 24),

            // Botão único de confirmação
            FilledButton.icon(
              onPressed: _saving ? null : _submit,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                backgroundColor: _entry.color,
              ),
              icon: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.check_circle_outline_rounded, size: 20),
              label: Text(
                _saving ? 'Registrando...' : _entry.confirmLabel,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
