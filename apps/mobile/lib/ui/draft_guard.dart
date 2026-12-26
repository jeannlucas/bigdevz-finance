import 'package:flutter/material.dart';

/// Pergunta antes de fechar um formulário com dados digitados. Vale para Esc,
/// clique fora, Voltar e para o botão de fechar, que deve usar `maybePop`.
/// Em bottom sheet, use também `enableDrag: false`: o arraste não passa aqui.
class DraftGuard extends StatefulWidget {
  const DraftGuard({super.key, required this.isDirty, required this.child});

  final bool Function() isDirty;
  final Widget child;

  @override
  State<DraftGuard> createState() => _DraftGuardState();
}

class _DraftGuardState extends State<DraftGuard> {
  bool _asking = false;

  Future<void> _onPop() async {
    if (_asking) return;
    if (widget.isDirty()) {
      _asking = true;
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Descartar este lançamento?'),
          content: const Text('O que você digitou ainda não foi salvo.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Descartar'),
            ),
            FilledButton(
              autofocus: true,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Continuar editando'),
            ),
          ],
        ),
      );
      _asking = false;
      if (discard != true) return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _onPop();
    },
    child: widget.child,
  );
}
