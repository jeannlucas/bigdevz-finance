import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ui/app_brand.dart';
import '../../ui/app_icons.dart';
import '../../ui/app_tokens.dart';
import '../../ui/theme.dart';
import '../accounts/accounts_tab.dart';
import '../agreements/agreements_tab.dart';
import '../alerts/alerts_repository.dart';
import '../auth/auth_models.dart';
import '../auth/profile_edit_dialog.dart';
import '../auth/session_controller.dart';
import '../device/device_controller.dart';
import '../device/device_invites.dart';
import '../payables/cards_screen.dart';
import '../payables/payables_tab.dart';
import '../planning/planning_screen.dart';
import '../reconciliation/bank_check_screen.dart';
import '../settings/preferences_controller.dart';
import '../settings/settings_screen.dart';
import '../statement/statement_tab.dart';
import '../summary/summary.dart';
import '../summary/summary_tab.dart';
import 'account_sheet.dart';
import 'launch_menu.dart';
import 'notifications_modal.dart';
import 'side_menu.dart';
import 'space_selector.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = HomeTab.start;

  /// Abas visitadas, para o Voltar do navegador (ou do sistema).
  final List<({int tab, String? agreements, String? payables})> _history = [];
  String? _agreementsFilter;
  String? _payablesFilter;
  SpaceSummary? _summary;
  int? _unreadAlertsCount;
  int? _lastDataVersion;
  int? _lastSpaceId;
  DeviceController? _device;
  bool _inviting = false;

  /// Contexto com o tema do espaço, para painéis abertos sem um toque na tela.
  BuildContext? _themedContext;

  @override
  void initState() {
    super.initState();
    final device = _device = context.read<DeviceController?>();
    final userId = context.read<SessionController>().user?.id;
    if (device == null) return;
    device.addListener(_onDeviceChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (userId != null) await device.refresh(userId);
      _onDeviceChanged();
    });
  }

  @override
  void dispose() {
    _device?.removeListener(_onDeviceChanged);
    super.dispose();
  }

  /// Abre o que a notificação tocada pede ou oferece o convite que falta.
  Future<void> _onDeviceChanged() async {
    final device = _device;
    if (device == null || !mounted) return;
    final notice = device.takeNotice();
    if (notice != null) return _openNotice(notice.kind, notice.spaceId);
    if (_inviting || device.busy) return;
    _inviting = true;
    await showDeviceInvites(context, device);
    _inviting = false;
  }

  Future<void> _openNotice(String kind, int spaceId) async {
    final session = context.read<SessionController>();
    final space = session.spaces.where((s) => s.id == spaceId).firstOrNull;
    if (space != null) await session.selectSpace(space);
    if (!mounted) return;
    // Janelas abertas antes do toque ficariam por cima do aviso.
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (kind == 'bank') {
      return _select(HomeTab.reconciliation);
    }
    if (kind != 'due' && kind != 'connection') return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openNotifications(_themedContext ?? context);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = context.watch<SessionController>();
    if (_lastDataVersion != session.dataVersion ||
        _lastSpaceId != session.activeSpace?.id) {
      _lastDataVersion = session.dataVersion;
      _lastSpaceId = session.activeSpace?.id;
      _refreshSummary();
    }
  }

  Future<void> _refreshSummary() async {
    final session = context.read<SessionController>();
    final space = session.activeSpace;
    if (space == null) return;
    try {
      final summaryFuture = context.read<SummaryRepository>().load(space.id);
      final alertsRepo = context.read<AlertsRepository?>();
      final alertsFuture = alertsRepo?.badge(space.id);

      final summary = await summaryFuture;
      final unreadAlerts = alertsFuture != null ? await alertsFuture : null;

      if (mounted) {
        setState(() {
          _summary = summary;
          if (unreadAlerts != null) {
            _unreadAlertsCount = unreadAlerts;
          }
        });
      }
    } catch (_) {
      // Falha silenciosa
    }
  }

  /// Troca de aba registrando a atual no histórico. Chamar dentro de setState.
  void _goTo(int tab) {
    if (tab == _tab) return;
    _history.add((
      tab: _tab,
      agreements: _agreementsFilter,
      payables: _payablesFilter,
    ));
    _tab = tab;
  }

  void _goBack() {
    if (_history.isEmpty) return;
    setState(() {
      final previous = _history.removeLast();
      _tab = previous.tab;
      _agreementsFilter = previous.agreements;
      _payablesFilter = previous.payables;
    });
  }

  void _handleNavigation(int tab, {String? filter}) {
    setState(() {
      _goTo(tab);
      if (tab == 2) {
        _agreementsFilter = filter ?? 'open';
      } else if (tab == 3) {
        _payablesFilter = filter ?? 'open';
      }
    });
  }

  /// Abre um destino pelo menu, sempre com os filtros iniciais.
  void _select(int tab) => setState(() {
    _goTo(tab);
    if (tab == HomeTab.receivables) _agreementsFilter = 'open';
    if (tab == HomeTab.payables) _payablesFilter = 'open';
  });

  Widget _screenFor(int tab, Space space) => switch (tab) {
    HomeTab.cards => CardsScreen(space: space),
    HomeTab.forecast => PlanningScreen(space: space),
    HomeTab.reconciliation => BankCheckScreen(space: space),
    _ => const SettingsScreen(),
  };

  Future<void> _openNotifications(BuildContext context) async {
    await showNotificationsModal(
      context,
      summary: _summary,
      onNavigate: _handleNavigation,
    );
    if (mounted) _refreshSummary();
  }

  Future<void> _openAccountSheet(BuildContext context, Space space) async {
    final session = context.read<SessionController>();
    final action = await showAccountSheet(
      context,
      user: session.user,
      space: space,
    );
    if (!context.mounted) return;
    switch (action) {
      case null:
        break;
      case EditProfileAction():
        await showProfileEditDialog(context);
      case LogoutAction():
        _confirmLogout(context, session);
      case OpenDestinationAction(:final tab):
        await Navigator.of(context).push(
          spaceRoute<void>(isPf: space.isPf, child: _screenFor(tab, space)),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final preferences = context.watch<PreferencesController?>();
    final space = session.activeSpace!;
    final platformBrightness = MediaQuery.platformBrightnessOf(context);
    final isDark = switch (preferences?.themeMode ?? ThemeMode.system) {
      ThemeMode.system => platformBrightness == Brightness.dark,
      ThemeMode.dark => true,
      ThemeMode.light => false,
    };
    final brightness = isDark ? Brightness.dark : Brightness.light;
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 840;

    // Ao trocar de espaço, o perfil pode não ter acesso ao destino aberto.
    final tab = HomeTab.isAllowed(_tab, space) ? _tab : HomeTab.start;
    final bodyContent = KeyedSubtree(
      key: ValueKey('space-${space.id}-tab-$tab'),
      child: switch (tab) {
        0 => SummaryTab(
          space: space,
          onOpenTab: _handleNavigation,
          onOpenNotifications: () => _openNotifications(context),
        ),
        1 => StatementTab(
          key: ValueKey('statement-tab-${space.id}'),
          space: space,
        ),
        2 => AgreementsTab(
          key: ValueKey('agreements-tab-${space.id}-$_agreementsFilter'),
          space: space,
          initialFilter: _agreementsFilter ?? 'open',
        ),
        3 => PayablesTab(
          key: ValueKey('payables-tab-${space.id}-$_payablesFilter'),
          space: space,
          initialFilter: _payablesFilter ?? 'open',
        ),
        4 => AccountsTab(space: space),
        _ => _screenFor(tab, space),
      },
    );

    final notificationCount =
        _unreadAlertsCount ??
        ((_summary?.payables.overdueCount ?? 0) +
            (_summary?.overdueInstallments ?? 0) +
            ((_summary?.payables.awaitingAmountCount ?? 0) > 0 ? 1 : 0));

    // Cor e conteúdo vinculados ao espaço: a chave descarta todo estado do anterior.
    return PopScope(
      canPop: _history.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: Theme(
        data: buildTheme(brightness, seed: seedForSpace(space.isPf)),
        child: Builder(
          builder: (context) {
            _themedContext = context;
            if (isDesktop) {
              final compact = width < 1100;
              final menuWidth = compact
                  ? SideMenu.compactWidth
                  : SideMenu.width;
              final media = MediaQuery.of(context);
              return Scaffold(
                body: Column(
                  children: [
                    _DesktopTopBar(
                      space: space,
                      notificationCount: notificationCount,
                      onOpenNotifications: () => _openNotifications(context),
                    ),
                    const Divider(height: 1, thickness: 1),
                    Expanded(
                      child: Row(
                        children: [
                          SideMenu(
                            session: session,
                            space: space,
                            selected: tab,
                            compact: compact,
                            onSelect: _select,
                            onEditProfile: () => showProfileEditDialog(context),
                            onLogout: () => _confirmLogout(context, session),
                          ),
                          const VerticalDivider(width: 1, thickness: 1),
                          Expanded(
                            // As telas se ajustam ao espaço que sobra do menu.
                            child: MediaQuery(
                              data: media.copyWith(
                                size: Size(
                                  media.size.width - menuWidth - 1,
                                  media.size.height,
                                ),
                              ),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 1280,
                                  ),
                                  child: bodyContent,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }

            return Scaffold(
              appBar: AppBar(
                titleSpacing: AppTokens.p12,
                automaticallyImplyLeading: false,
                title: Align(
                  alignment: Alignment.centerLeft,
                  child: SpaceSelector(
                    spaces: session.spaces,
                    active: space,
                    height: 44,
                  ),
                ),
                actions: [
                  _NotificationBellButton(
                    count: notificationCount,
                    onTap: () => _openNotifications(context),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: IconButton(
                      tooltip: 'Conta',
                      icon: UserAvatar(user: session.user, size: 30),
                      onPressed: () => _openAccountSheet(context, space),
                    ),
                  ),
                ],
              ),
              body: bodyContent,
              floatingActionButton: space.canMoveMoney && HomeTab.isMain(tab)
                  ? LaunchFloatingButton(space: space)
                  : null,
              bottomNavigationBar: NavigationBar(
                // Destino aberto no computador e janela estreitada em seguida:
                // nenhuma das cinco abas corresponde a ele.
                selectedIndex: HomeTab.isMain(tab) ? tab : HomeTab.start,
                indicatorColor: HomeTab.isMain(tab) ? null : Colors.transparent,
                onDestinationSelected: _select,
                destinations: [
                  for (final destination in mainDestinations)
                    NavigationDestination(
                      icon: AppIcon(destination.icon, size: 22),
                      label: destination.label,
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  void _confirmLogout(BuildContext context, SessionController session) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirmar saída'),
        content: const Text('Deseja realmente sair da sua conta?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              session.logout();
            },
            child: const Text('Sair'),
          ),
        ],
      ),
    );
  }
}

/// Faixa superior do computador: marca, avisos e lançamento.
class _DesktopTopBar extends StatelessWidget {
  const _DesktopTopBar({
    required this.space,
    required this.notificationCount,
    required this.onOpenNotifications,
  });

  final Space space;
  final int notificationCount;
  final VoidCallback onOpenNotifications;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: SizedBox(
        height: 56,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppTokens.p16),
          child: Row(
            children: [
              const BrandHeader(compact: true),
              const Spacer(),
              _NotificationBellButton(
                count: notificationCount,
                onTap: onOpenNotifications,
              ),
              if (space.canMoveMoney) ...[
                const SizedBox(width: AppTokens.p12),
                LaunchMenuButton(space: space),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _NotificationBellButton extends StatelessWidget {
  const _NotificationBellButton({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final button = IconButton(
      tooltip: count > 0 ? '$count notificação(ões)' : 'Notificações',
      icon: const AppIcon(AppIcons.notification, size: 22),
      onPressed: onTap,
    );

    if (count == 0) return button;

    return Badge(
      backgroundColor: AppTokens.expense,
      textColor: Colors.white,
      label: Text(
        count > 9 ? '9+' : '$count',
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10),
      ),
      offset: const Offset(-4, 4),
      child: button,
    );
  }
}
