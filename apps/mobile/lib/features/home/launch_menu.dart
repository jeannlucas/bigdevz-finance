import 'package:flutter/material.dart';

import '../../ui/app_icons.dart';
import '../../ui/app_tokens.dart';
import '../agreements/agreement_form_screen.dart';
import '../auth/auth_models.dart';
import '../payables/direct_expense_modal.dart';
import '../payables/payable_form_screen.dart';
import '../transfers/transfer_form_screen.dart';

typedef _LaunchEntry = ({
  String title,
  String hint,
  List<List<dynamic>> icon,
  Future<void> Function(BuildContext, {required Space space}) open,
});

/// Todos os lançamentos, em linguagem comum: o que mexe no saldo agora vem
/// antes do que só fica agendado.
final List<_LaunchEntry> _entries = [
  (
    title: 'Já paguei',
    hint: 'Sai do saldo agora',
    icon: AppIcons.moneyOut,
    open: showDirectExpenseModal,
  ),
  (
    title: 'Já recebi',
    hint: 'Entra no saldo agora',
    icon: AppIcons.moneyIn,
    open: showDirectIncomeModal,
  ),
  (
    title: 'Vou pagar',
    hint: 'Fica agendada, não mexe no saldo',
    icon: AppIcons.payables,
    open: showPayableFormModal,
  ),
  (
    title: 'Vou receber',
    hint: 'Fica agendada, não mexe no saldo',
    icon: AppIcons.receivables,
    open: showAgreementFormModal,
  ),
  (
    title: 'Transferir',
    hint: 'Entre as suas contas',
    icon: AppIcons.transfer,
    open: showTransferFormModal,
  ),
];

/// Botão "Lançar" do computador, com a lista logo abaixo.
class LaunchMenuButton extends StatelessWidget {
  const LaunchMenuButton({super.key, required this.space});

  final Space space;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    alignmentOffset: const Offset(-150, 6),
    menuChildren: [
      for (final entry in _entries)
        MenuItemButton(
          leadingIcon: AppIcon(entry.icon, size: 20),
          style: MenuItemButton.styleFrom(
            minimumSize: const Size(250, 52),
            padding: const EdgeInsets.symmetric(horizontal: 14),
          ),
          onPressed: () => entry.open(context, space: space),
          child: _EntryText(entry: entry),
        ),
    ],
    builder: (context, controller, _) => FilledButton.icon(
      key: const ValueKey('launch_button'),
      onPressed: () =>
          controller.isOpen ? controller.close() : controller.open(),
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      icon: AppIcon(
        AppIcons.add,
        size: 18,
        color: Theme.of(context).colorScheme.onPrimary,
      ),
      label: const Text('Lançar'),
    ),
  );
}

/// Botão "Lançar" do celular, flutuando acima da barra inferior.
class LaunchFloatingButton extends StatelessWidget {
  const LaunchFloatingButton({super.key, required this.space});

  final Space space;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FloatingActionButton.extended(
      key: const ValueKey('launch_button'),
      heroTag: null,
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      onPressed: () => _openSheet(context),
      icon: AppIcon(AppIcons.add, size: 20, color: scheme.onPrimary),
      label: const Text('Lançar'),
    );
  }

  Future<void> _openSheet(BuildContext context) async {
    final entry = await showModalBottomSheet<_LaunchEntry>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppTokens.p8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final entry in _entries)
                ListTile(
                  leading: AppIcon(entry.icon),
                  title: _EntryText(entry: entry),
                  onTap: () => Navigator.of(sheetContext).pop(entry),
                ),
            ],
          ),
        ),
      ),
    );
    if (entry != null && context.mounted) {
      await entry.open(context, space: space);
    }
  }
}

class _EntryText extends StatelessWidget {
  const _EntryText({required this.entry});

  final _LaunchEntry entry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          entry.title,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          entry.hint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
