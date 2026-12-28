import 'package:flutter/material.dart';

import '../../../core/dates.dart';
import '../../../core/money.dart';
import '../../../core/text_formatters.dart';
import '../../../ui/app_tokens.dart';
import '../../categories/category_picker_field.dart';
import '../data/pluggy_models.dart';
import '../data/pluggy_repository.dart';

/// Com [target], baixa uma conta em aberto; sem ele, cria um lançamento.
typedef PluggyDecision = ({PluggyTarget? target, String name, int? categoryId});

Future<PluggyDecision?> showPluggyDecisionDialog(
  BuildContext context, {
  required PluggyRepository repository,
  required int spaceId,
  required PluggyImportedTxItem transaction,
}) => showDialog<PluggyDecision>(
  context: context,
  builder: (_) => _DecisionDialog(
    repository: repository,
    spaceId: spaceId,
    transaction: transaction,
  ),
);

class _DecisionDialog extends StatefulWidget {
  const _DecisionDialog({
    required this.repository,
    required this.spaceId,
    required this.transaction,
  });

  final PluggyRepository repository;
  final int spaceId;
  final PluggyImportedTxItem transaction;

  @override
  State<_DecisionDialog> createState() => _DecisionDialogState();
}

class _DecisionDialogState extends State<_DecisionDialog> {
  late final _name = TextEditingController(
    text: toFinancialUpper(
      widget.transaction.counterpartyName ?? widget.transaction.description,
    ),
  );
  bool _existing = false;
  int? _categoryId;
  PluggyTarget? _target;
  late Future<List<PluggyTarget>> _options = _loadOptions();

  Future<List<PluggyTarget>> _loadOptions() =>
      widget.repository.fetchOptions(widget.spaceId, widget.transaction.id);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tx = widget.transaction;
    final ready = _existing ? _target != null : _name.text.trim().isNotEmpty;

    return AlertDialog(
      title: Text(
        '${tx.isCredit ? 'Entrada' : 'Saída'} de ${Money(tx.amountCents.abs()).brl}',
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  const ButtonSegment(
                    value: false,
                    label: Text('Novo lançamento'),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(
                      tx.isCredit ? 'Conta a receber' : 'Conta a pagar',
                    ),
                  ),
                ],
                selected: {_existing},
                onSelectionChanged: (value) =>
                    setState(() => _existing = value.first),
              ),
              const SizedBox(height: AppTokens.p16),
              if (_existing) _openBills() else ..._newMovement(tx),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: ready
              ? () => Navigator.of(context).pop((
                  target: _existing ? _target : null,
                  name: _name.text.trim(),
                  categoryId: _categoryId,
                ))
              : null,
          child: const Text('Confirmar'),
        ),
      ],
    );
  }

  List<Widget> _newMovement(PluggyImportedTxItem tx) => [
    TextField(
      key: const ValueKey('pluggy-name'),
      controller: _name,
      maxLength: 120,
      inputFormatters: const [UpperCaseTextFormatter()],
      decoration: InputDecoration(
        labelText: tx.isCredit
            ? 'De quem você recebeu?'
            : 'Para quem você pagou?',
        helperText: tx.counterpartyName == null
            ? 'O banco não informou o nome.'
            : null,
      ),
      onChanged: (_) => setState(() {}),
    ),
    const SizedBox(height: AppTokens.p16),
    CategoryPickerField(
      spaceId: widget.spaceId,
      type: tx.isCredit ? 'income' : 'expense',
      selectedCategoryId: _categoryId,
      onChanged: (id) => setState(() => _categoryId = id),
    ),
  ];

  Widget _openBills() => FutureBuilder<List<PluggyTarget>>(
    future: _options,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      final options = snapshot.data;
      if (options == null) {
        return OutlinedButton(
          onPressed: () => setState(() => _options = _loadOptions()),
          child: const Text('Não carregou. Tentar de novo'),
        );
      }
      if (options.isEmpty) {
        return const Text('Nenhuma conta em aberto comporta este valor.');
      }
      return RadioGroup<int>(
        groupValue: _target?.id,
        onChanged: (id) => setState(
          () => _target = options.firstWhere((option) => option.id == id),
        ),
        child: Column(
          children: [
            for (final option in options)
              RadioListTile<int>(
                contentPadding: EdgeInsets.zero,
                value: option.id,
                title: Text(toFinancialUpper(option.title)),
                subtitle: Text(
                  '${option.amount.brl} em aberto · vence em ${formatDateBr(option.dueDate)}',
                ),
              ),
          ],
        ),
      );
    },
  );
}
