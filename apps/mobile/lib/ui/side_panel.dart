import 'package:flutter/material.dart';

import 'app_tokens.dart';

/// Abre um painel ao lado no computador, tela cheia no celular.
Future<T?> showSidePanel<T>(
  BuildContext context, {
  required String barrierLabel,
  required WidgetBuilder builder,
}) {
  final themes = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context, rootNavigator: true).context,
  );
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: barrierLabel,
    barrierColor: Colors.black54,
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220),
    pageBuilder: (panelContext, _, _) => themes.wrap(
      Align(
        alignment: Alignment.centerRight,
        child: SizedBox(
          width: MediaQuery.sizeOf(panelContext).width >= 640
              ? 420
              : double.infinity,
          height: double.infinity,
          child: Material(
            color: Theme.of(context).colorScheme.surface,
            child: SafeArea(child: Builder(builder: builder)),
          ),
        ),
      ),
    ),
    transitionBuilder: (_, animation, _, child) => SlideTransition(
      position: Tween(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
      child: child,
    ),
  );
}

/// Título do painel com o botão de fechar.
class SidePanelHeader extends StatelessWidget {
  const SidePanelHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppTokens.p16,
      AppTokens.p8,
      AppTokens.p8,
      AppTokens.p8,
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.close, size: 20),
          onPressed: () => Navigator.of(context).pop(),
          tooltip: 'Fechar',
        ),
      ],
    ),
  );
}
