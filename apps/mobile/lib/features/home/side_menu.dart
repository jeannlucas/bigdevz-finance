import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ui/app_icons.dart';
import '../../ui/app_tokens.dart';
import '../auth/auth_models.dart';
import '../auth/session_controller.dart';
import '../settings/preferences_controller.dart';
import 'space_selector.dart';

/// Destinos do menu. Os cinco primeiros são também as abas do celular.
class HomeTab {
  const HomeTab._();

  static const int start = 0;
  static const int statement = 1;
  static const int receivables = 2;
  static const int payables = 3;
  static const int accounts = 4;
  static const int cards = 5;
  static const int forecast = 6;
  static const int reconciliation = 7;
  static const int settings = 8;

  static bool isMain(int tab) => tab <= accounts;

  /// Previsão e conferência são restritas a quem administra o financeiro.
  static bool isAllowed(int tab, Space space) =>
      (tab != forecast && tab != reconciliation) ||
      space.isAdmin ||
      space.isFinancial;
}

typedef HomeDestination = ({
  int tab,
  List<List<dynamic>> icon,
  String label,
  String? hint,
});

const List<HomeDestination> mainDestinations = [
  (tab: HomeTab.start, icon: AppIcons.home, label: 'Início', hint: null),
  (
    tab: HomeTab.statement,
    icon: AppIcons.receipt,
    label: 'Extrato',
    hint: null,
  ),
  (
    tab: HomeTab.receivables,
    icon: AppIcons.receivables,
    label: 'A receber',
    hint: null,
  ),
  (
    tab: HomeTab.payables,
    icon: AppIcons.payables,
    label: 'A pagar',
    hint: null,
  ),
  (tab: HomeTab.accounts, icon: AppIcons.accounts, label: 'Contas', hint: null),
];

const HomeDestination cardsDestination = (
  tab: HomeTab.cards,
  icon: AppIcons.card,
  label: 'Cartões',
  hint: 'Cartões e contas que se repetem',
);

const List<HomeDestination> planningDestinations = [
  (
    tab: HomeTab.forecast,
    icon: AppIcons.forecast,
    label: 'Previsão de saldo',
    hint: 'Quanto você deve ter nos próximos dias',
  ),
  (
    tab: HomeTab.reconciliation,
    icon: AppIcons.reconcile,
    label: 'Conferir com o banco',
    hint: 'Compara com o extrato do banco',
  ),
];

const HomeDestination settingsDestination = (
  tab: HomeTab.settings,
  icon: AppIcons.settings,
  label: 'Configurações',
  hint: null,
);

/// Menu lateral do computador. Em janelas médias, o nome vai para baixo do
/// ícone: nenhum destino fica sem rótulo.
class SideMenu extends StatelessWidget {
  const SideMenu({
    super.key,
    required this.session,
    required this.space,
    required this.selected,
    required this.compact,
    required this.onSelect,
    required this.onEditProfile,
    required this.onLogout,
  });

  static const double width = 200;
  static const double compactWidth = 100;

  final SessionController session;
  final Space space;
  final int selected;
  final bool compact;
  final ValueChanged<int> onSelect;
  final VoidCallback onEditProfile;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    Widget item(HomeDestination destination) => _SideMenuItem(
      destination: destination,
      selected: destination.tab == selected,
      compact: compact,
      onTap: () => onSelect(destination.tab),
    );
    final planning = [
      for (final destination in planningDestinations)
        if (HomeTab.isAllowed(destination.tab, space)) item(destination),
    ];

    return Material(
      color: scheme.surface,
      child: SizedBox(
        width: compact ? compactWidth : width,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          child: Column(
            crossAxisAlignment: compact
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              SpaceSelector(
                spaces: session.spaces,
                active: space,
                compact: compact,
              ),
              const SizedBox(height: 10),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final destination in mainDestinations)
                        item(destination),
                      item(cardsDestination),
                      if (planning.isNotEmpty) ...[
                        if (compact)
                          const Divider(height: 13)
                        else
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                            child: Text(
                              'Planejamento',
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ...planning,
                      ],
                    ],
                  ),
                ),
              ),
              const Divider(height: 13),
              item(settingsDestination),
              _UserMenu(
                session: session,
                compact: compact,
                onEditProfile: onEditProfile,
                onLogout: onLogout,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SideMenuItem extends StatelessWidget {
  const _SideMenuItem({
    required this.destination,
    required this.selected,
    required this.compact,
    required this.onTap,
  });

  final HomeDestination destination;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    final radius = BorderRadius.circular(AppTokens.r8);
    final icon = AppIcon(
      destination.icon,
      size: compact ? 20 : 18,
      color: color,
    );
    final label = Text(
      destination.label,
      maxLines: compact ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      textAlign: compact ? TextAlign.center : TextAlign.start,
      style: TextStyle(
        fontSize: compact ? 10.5 : 13,
        height: compact ? 1.15 : null,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        color: color,
      ),
    );

    // O destaque acompanha o texto, mas o clique vale na largura toda.
    final content = Align(
      alignment: compact ? Alignment.center : Alignment.centerLeft,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        constraints: BoxConstraints(minHeight: compact ? 48 : 32),
        padding: compact
            ? const EdgeInsets.symmetric(horizontal: 4, vertical: 6)
            : const EdgeInsets.fromLTRB(8, 0, 10, 0),
        width: compact ? double.infinity : null,
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary.withValues(alpha: 0.12)
              : scheme.primary.withValues(alpha: 0),
          borderRadius: radius,
        ),
        child: compact
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [icon, const SizedBox(height: 3), label],
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  icon,
                  const SizedBox(width: 8),
                  Flexible(child: label),
                ],
              ),
      ),
    );

    final button = Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        key: ValueKey('menu_item_${destination.tab}'),
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: content,
        ),
      ),
    );
    final hint = destination.hint;
    return hint == null
        ? button
        : Tooltip(
            message: hint,
            waitDuration: const Duration(milliseconds: 500),
            // Ao lado, para não cobrir o item de baixo.
            positionDelegate: (position) => Offset(
              position.target.dx + position.targetSize.width / 2 + 8,
              position.target.dy - position.tooltipSize.height / 2,
            ),
            child: button,
          );
  }
}

/// Iniciais do usuário na cor do espaço ativo.
class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, required this.user, this.size = 22});

  final AppUser? user;
  final double size;

  static String nameOf(AppUser? user) => user?.name.trim().isNotEmpty == true
      ? user!.name.trim()
      : (user?.email ?? '');

  String get _initials {
    final text = nameOf(user);
    if (text.isEmpty) return 'U';
    final parts = text.split(RegExp(r'\s+'));
    final initials = parts.length >= 2
        ? '${parts[0][0]}${parts[1][0]}'
        : text.substring(0, text.length >= 2 ? 2 : 1);
    return initials.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: scheme.primary,
      child: ExcludeSemantics(
        child: Text(
          _initials,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontSize: size * 0.4,
            fontWeight: FontWeight.w700,
            color: scheme.onPrimary,
          ),
        ),
      ),
    );
  }
}

class _UserMenu extends StatelessWidget {
  const _UserMenu({
    required this.session,
    required this.compact,
    required this.onEditProfile,
    required this.onLogout,
  });

  final SessionController session;
  final bool compact;
  final VoidCallback onEditProfile;
  final VoidCallback onLogout;

  static const _themes = [
    (ThemeMode.system, 'Tema automático', AppIcons.computer),
    (ThemeMode.light, 'Tema claro', AppIcons.sun),
    (ThemeMode.dark, 'Tema escuro', AppIcons.moon),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final preferences = context.watch<PreferencesController?>();
    final name = UserAvatar.nameOf(session.user);

    return MenuAnchor(
      menuChildren: [
        MenuItemButton(
          leadingIcon: const AppIcon(AppIcons.edit, size: 18),
          onPressed: onEditProfile,
          child: const Text('Editar perfil'),
        ),
        if (preferences != null) ...[
          const Divider(height: 9),
          for (final (mode, label, icon) in _themes)
            MenuItemButton(
              leadingIcon: AppIcon(icon, size: 18),
              trailingIcon: Icon(
                Icons.check_rounded,
                size: 18,
                color: preferences.themeMode == mode
                    ? scheme.primary
                    : Colors.transparent,
              ),
              onPressed: () => preferences.setThemeMode(mode),
              child: Text(label),
            ),
          const Divider(height: 9),
          MenuItemButton(
            leadingIcon: AppIcon(
              preferences.obscureValues ? AppIcons.view : AppIcons.viewOff,
              size: 18,
            ),
            onPressed: preferences.togglePrivacy,
            child: Text(
              preferences.obscureValues ? 'Mostrar valores' : 'Ocultar valores',
            ),
          ),
        ],
        const Divider(height: 9),
        MenuItemButton(
          leadingIcon: AppIcon(AppIcons.logout, size: 18, color: scheme.error),
          onPressed: onLogout,
          child: Text('Sair', style: TextStyle(color: scheme.error)),
        ),
      ],
      builder: (context, controller, _) => Tooltip(
        message: name,
        child: InkWell(
          key: const ValueKey('user_menu'),
          borderRadius: BorderRadius.circular(AppTokens.r8),
          onTap: () =>
              controller.isOpen ? controller.close() : controller.open(),
          child: SizedBox(
            height: compact ? 44 : 36,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisAlignment: compact
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                children: [
                  UserAvatar(user: session.user, size: compact ? 28 : 22),
                  if (!compact) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(Icons.keyboard_arrow_up_rounded, size: 16),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
