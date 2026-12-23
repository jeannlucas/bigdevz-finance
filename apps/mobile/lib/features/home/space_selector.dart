import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ui/app_icons.dart';
import '../../ui/app_tokens.dart';
import '../auth/auth_models.dart';
import '../auth/session_controller.dart';

/// Etiqueta curta do tipo do espaço: azul para PF e verde para PJ.
class SpaceKindTag extends StatelessWidget {
  const SpaceKindTag({super.key, required this.space});

  final Space space;

  @override
  Widget build(BuildContext context) {
    final color = colorFor(context, isPf: space.isPf);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        space.kind,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  static Color colorFor(BuildContext context, {required bool isPf}) {
    final seed = isPf ? AppTokens.pfSeed : AppTokens.pjSeed;
    return Theme.of(context).brightness == Brightness.dark
        ? Color.lerp(seed, Colors.white, 0.6)!
        : seed;
  }
}

/// Seletor do espaço ativo, do tamanho do próprio conteúdo.
class SpaceSelector extends StatelessWidget {
  const SpaceSelector({
    super.key,
    required this.spaces,
    required this.active,
    this.height = 34,
    this.compact = false,
  });

  final List<Space> spaces;
  final Space active;
  final double height;

  /// Mostra só o ícone e a etiqueta; o nome fica na dica.
  final bool compact;

  static List<List<dynamic>> _icon(Space space) =>
      space.isPf ? AppIcons.user : AppIcons.business;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      menuChildren: [
        for (final space in spaces)
          MenuItemButton(
            key: ValueKey('space_option_${space.kind}'),
            leadingIcon: AppIcon(_icon(space), size: 18),
            trailingIcon: Icon(
              Icons.check_rounded,
              size: 18,
              color: space.id == active.id
                  ? scheme.primary
                  : Colors.transparent,
            ),
            onPressed: () =>
                context.read<SessionController>().selectSpace(space),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 200),
                  child: Text(
                    space.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: AppTokens.p8),
                SpaceKindTag(space: space),
              ],
            ),
          ),
      ],
      builder: (context, controller, _) => Tooltip(
        message: 'Trocar de espaço: ${active.name} (${active.kind})',
        child: Material(
          color: scheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTokens.r8),
            side: BorderSide(color: scheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('space_selector'),
            onTap: () =>
                controller.isOpen ? controller.close() : controller.open(),
            child: SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!compact) ...[
                      AppIcon(_icon(active), size: 16),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          active.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    SpaceKindTag(space: active),
                    const SizedBox(width: 2),
                    const Icon(Icons.keyboard_arrow_down_rounded, size: 16),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
