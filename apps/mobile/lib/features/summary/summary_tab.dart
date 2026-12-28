import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../ui/app_brand.dart';
import '../../ui/app_icons.dart';
import '../../ui/app_tokens.dart';
import '../../ui/widgets.dart';
import '../accounts/account.dart';
import '../accounts/account_form_screen.dart';
import '../accounts/accounts_repository.dart';
import '../accounts/wise_wallet_panel.dart';
import '../alerts/alert_row.dart';
import '../alerts/alerts_repository.dart';
import '../auth/auth_models.dart';
import '../auth/session_controller.dart';
import '../home/side_menu.dart';
import '../settings/preferences_controller.dart';
import 'balance_projection_chart.dart';
import 'summary.dart';
import 'summary_cards.dart';

typedef _StartData = ({
  SpaceSummary summary,
  List<Account> accounts,

  /// Nulo quando os avisos não puderam ser carregados.
  List<AlertItem>? alerts,
});

/// Início: saldo e previsão, o que precisa de ação, resultado do mês,
/// compromissos e onde está o dinheiro.
class SummaryTab extends StatefulWidget {
  const SummaryTab({
    super.key,
    required this.space,
    required this.onOpenTab,
    this.onOpenNotifications,
  });

  final Space space;

  /// Abre um destino de [HomeTab], já filtrado quando fizer sentido.
  final void Function(int tab, {String? filter}) onOpenTab;
  final Future<void> Function()? onOpenNotifications;

  @override
  State<SummaryTab> createState() => _SummaryTabState();
}

class _SummaryTabState extends State<SummaryTab> {
  bool _localObscure = false;

  /// Contas e avisos complementam a tela: sem eles, o resumo ainda aparece.
  Future<T?> _optional<T>(Future<T>? future) async {
    try {
      return await future;
    } catch (_) {
      return null;
    }
  }

  Future<_StartData> _load() async {
    final spaceId = widget.space.id;
    final accounts = _optional(
      Provider.of<AccountsRepository?>(context, listen: false)?.list(spaceId),
    );
    final alerts = _optional(
      Provider.of<AlertsRepository?>(context, listen: false)?.list(spaceId),
    );
    final summary = await context.read<SummaryRepository>().load(spaceId);
    return (
      summary: summary,
      accounts: await accounts ?? const <Account>[],
      alerts: (await alerts)?.alerts,
    );
  }

  @override
  Widget build(BuildContext context) {
    final preferences = context.watch<PreferencesController?>();
    final obscure = preferences?.obscureValues ?? _localObscure;

    return LoadView<_StartData>(
      load: _load,
      loading: const _StartSkeleton(),
      builder: (context, data, refresh) => RefreshIndicator(
        onRefresh: refresh,
        child: _StartLayout(
          children: _sections(
            context,
            data: data,
            refresh: refresh,
            obscure: obscure,
            onToggleVisibility: () => preferences != null
                ? preferences.togglePrivacy()
                : setState(() => _localObscure = !_localObscure),
          ),
        ),
      ),
    );
  }

  List<Widget> _sections(
    BuildContext context, {
    required _StartData data,
    required Future<void> Function() refresh,
    required bool obscure,
    required VoidCallback onToggleVisibility,
  }) {
    final (:summary, :accounts, :alerts) = data;
    final space = widget.space;
    final payables = summary.payables;
    final next30Receivable = summary.receivableDueNext30DaysTotal;
    String money(Money value) => obscure ? r'R$ ••••••••' : value.brl;

    return [
      _Greeting(space: space),
      _BalanceHeroCard(
        space: space,
        summary: summary,
        obscure: obscure,
        onToggleVisibility: onToggleVisibility,
        onOpenForecast: HomeTab.isAllowed(HomeTab.forecast, space)
            ? () => widget.onOpenTab(HomeTab.forecast)
            : null,
      ),
      if (summary.bankToCheck > 0 &&
          HomeTab.isAllowed(HomeTab.reconciliation, space))
        BankCheckCard(
          key: const ValueKey('summary-bank-check'),
          count: summary.bankToCheck,
          onOpen: () => widget.onOpenTab(HomeTab.reconciliation),
        ),
      _Pair(
        first: alerts == null
            ? null
            : AttentionCard(
                // Os movimentos para conferir já têm cartão próprio.
                alerts: [
                  for (final alert in alerts)
                    if (!alert.isBankToCheck) alert,
                ],
                overdueCount:
                    payables.overdueCount + summary.overdueInstallments,
                obscure: obscure,
                onResolve: (alert) => openAlert(
                  context,
                  space: space,
                  alert: alert,
                  onFallback: () =>
                      widget.onOpenTab(HomeTab.receivables, filter: 'overdue'),
                  onOpenBankCheck: () =>
                      widget.onOpenTab(HomeTab.reconciliation),
                ),
                onOpenAll: () async {
                  await widget.onOpenNotifications?.call();
                  if (mounted) await refresh();
                },
              ),
        second: summary.monthly.isEmpty
            ? null
            : MonthResultCard(
                months: summary.monthly,
                obscure: obscure,
                onOpenStatement: () => widget.onOpenTab(HomeTab.statement),
              ),
      ),
      _Pair(
        first: CommitmentsCard(
          key: const ValueKey('summary-payables'),
          title: 'A pagar',
          total: money(payables.openTotal),
          onOpen: () => widget.onOpenTab(HomeTab.payables, filter: 'open'),
          lines: [
            if (payables.overdueCount > 0)
              (
                label: payables.overdueCount == 1
                    ? '1 vencida'
                    : '${payables.overdueCount} vencidas',
                value: money(payables.overdueTotal),
                alert: true,
                onTap: () =>
                    widget.onOpenTab(HomeTab.payables, filter: 'overdue'),
              ),
            (
              label: 'Próximos 30 dias',
              value: money(payables.dueNext30DaysTotal),
              alert: false,
              onTap: () =>
                  widget.onOpenTab(HomeTab.payables, filter: 'next_30_days'),
            ),
            if (payables.awaitingAmountCount > 0)
              (
                label: 'Valor a informar',
                value: payables.awaitingAmountCount == 1
                    ? '1 conta'
                    : '${payables.awaitingAmountCount} contas',
                alert: false,
                onTap: () => widget.onOpenTab(
                  HomeTab.payables,
                  filter: 'awaiting_amount',
                ),
              ),
          ],
        ),
        second: CommitmentsCard(
          key: const ValueKey('summary-receivables'),
          title: 'A receber',
          total: money(summary.receivableRemaining),
          onOpen: () => widget.onOpenTab(HomeTab.receivables, filter: 'open'),
          lines: [
            if (summary.overdueInstallments > 0)
              (
                label: 'Vencidas',
                value: summary.overdueInstallments == 1
                    ? '1 parcela'
                    : '${summary.overdueInstallments} parcelas',
                alert: true,
                onTap: () =>
                    widget.onOpenTab(HomeTab.receivables, filter: 'overdue'),
              ),
            if (next30Receivable != null)
              (
                label: 'Próximos 30 dias',
                value: money(next30Receivable),
                alert: false,
                onTap: () => widget.onOpenTab(
                  HomeTab.receivables,
                  filter: 'next_30_days',
                ),
              ),
          ],
        ),
      ),
      if (accounts.any((account) => account.wiseCurrencies.isNotEmpty))
        WiseDashboardCard(accounts: accounts, obscure: obscure),
      _Pair(
        sameHeight: false,
        first: AccountsBalanceCard(
          key: const ValueKey('summary-accounts'),
          accounts: accounts,
          accountsCount: summary.accountsCount,
          obscure: obscure,
          onOpen: () => summary.accountsCount == 0
              ? showAccountFormModal(context, space: space)
              : widget.onOpenTab(HomeTab.accounts),
        ),
        second: CategoryBreakdownCard(
          categories: summary.categories,
          obscure: obscure,
        ),
      ),
    ];
  }
}

/// Coluna central com o espaçamento da tela, também usada no carregamento.
class _StartLayout extends StatelessWidget {
  const _StartLayout({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final desktop = MediaQuery.sizeOf(context).width >= 840;
    final side = desktop ? AppTokens.p24 : AppTokens.p16;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1280),
        child: ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            side,
            AppTokens.p16,
            side,
            desktop ? AppTokens.p24 : AppTokens.launchClearance,
          ),
          itemCount: children.length,
          separatorBuilder: (_, _) => const SizedBox(height: AppTokens.p16),
          itemBuilder: (_, index) => children[index],
        ),
      ),
    );
  }
}

/// Dois cartões lado a lado quando há largura, um sobre o outro no celular.
class _Pair extends StatelessWidget {
  const _Pair({this.first, this.second, this.sameHeight = true});

  final Widget? first;
  final Widget? second;

  /// Desligado quando um cartão cresce sozinho ou não permite medir a altura.
  final bool sameHeight;

  @override
  Widget build(BuildContext context) {
    final cards = [?first, ?second];
    if (cards.length < 2) return Column(children: cards);
    if (MediaQuery.sizeOf(context).width < 840) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          cards.first,
          const SizedBox(height: AppTokens.p16),
          cards.last,
        ],
      );
    }
    final row = Row(
      crossAxisAlignment: sameHeight
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.start,
      children: [
        Expanded(child: cards.first),
        const SizedBox(width: AppTokens.p16),
        Expanded(child: cards.last),
      ],
    );
    return sameHeight ? IntrinsicHeight(child: row) : row;
  }
}

class _Greeting extends StatelessWidget {
  const _Greeting({required this.space});

  final Space space;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = context.watch<SessionController>().user;
    final first = user?.name.trim().split(RegExp(r'\s+')).first ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          first.isEmpty ? 'Olá' : 'Olá, $first',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '${space.name} · ${formatLongDate(DateTime.now())}',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// Saldo de hoje e para onde ele vai nos próximos 30 dias.
class _BalanceHeroCard extends StatelessWidget {
  const _BalanceHeroCard({
    required this.space,
    required this.summary,
    required this.obscure,
    required this.onToggleVisibility,
    this.onOpenForecast,
  });

  final Space space;
  final SpaceSummary summary;
  final bool obscure;
  final VoidCallback onToggleVisibility;
  final VoidCallback? onOpenForecast;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final points = summary.projection;
    final balance = _balance(context);
    final forecast = points.isEmpty ? null : _forecast(context, points);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: AppTokens.cardGradientFor(isPf: space.isPf),
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(AppTokens.r24),
        // No tema escuro, o fim do degradê se confunde com o fundo.
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTokens.r24),
        child: Stack(
          children: [
            if (forecast == null) const BrandWatermark(size: 160),
            Padding(
              padding: const EdgeInsets.all(AppTokens.p20),
              child: forecast == null
                  ? balance
                  : wide
                  ? Row(
                      children: [
                        Expanded(flex: 2, child: balance),
                        const SizedBox(width: AppTokens.p24),
                        Expanded(flex: 3, child: forecast),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        balance,
                        const SizedBox(height: AppTokens.p20),
                        forecast,
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _balance(BuildContext context) {
    final archived = summary.archivedAccountsCount;
    final accounts = summary.accountsCount;
    final figure = Theme.of(context).textTheme.headlineMedium?.copyWith(
      fontWeight: FontWeight.w800,
      color: Colors.white,
      letterSpacing: -0.6,
      fontSize: 32,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Flexible(
              child: Text(
                'Saldo disponível',
                style: TextStyle(color: Colors.white70, fontSize: 14),
              ),
            ),
            const SizedBox(width: AppTokens.p4),
            IconButton(
              onPressed: onToggleVisibility,
              tooltip: obscure ? 'Mostrar saldo' : 'Ocultar saldo',
              icon: AppIcon(
                obscure ? AppIcons.view : AppIcons.viewOff,
                color: Colors.white70,
                size: 18,
              ),
            ),
          ],
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: obscure
              ? Text(r'R$ ••••••••', style: figure)
              // Depois de um lançamento, o valor caminha até o novo saldo.
              : TweenAnimationBuilder<int>(
                  tween: IntTween(end: summary.balance.cents),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 500),
                  curve: Curves.easeOutCubic,
                  builder: (_, cents, _) =>
                      MoneyText(Money(cents), style: figure),
                ),
        ),
        const SizedBox(height: AppTokens.p8),
        Text(
          [
            '$accounts ${accounts == 1 ? 'conta' : 'contas'}',
            if (archived > 0)
              '$archived ${archived == 1 ? 'arquivada' : 'arquivadas'}',
          ].join(', '),
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        const SizedBox(height: AppTokens.p12),
        const CardBrandSignature(color: Colors.white60),
      ],
    );
  }

  Widget _forecast(BuildContext context, List<ProjectionPoint> points) {
    final last = points.last;
    final lowest = BalanceProjectionChart.lowest(points);
    final drops = lowest.balance.cents < summary.balance.cents;
    const small = TextStyle(color: Colors.white70, fontSize: 13);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppTokens.p12,
          children: [
            Text.rich(
              TextSpan(
                text: 'Previsto para ${formatDayMonth(last.date)}  ',
                style: small,
                children: [
                  TextSpan(
                    text: obscure ? r'R$ ••••••••' : last.balance.brl,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            if (onOpenForecast != null)
              TextButton(
                onPressed: onOpenForecast,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 36),
                  padding: EdgeInsets.zero,
                ),
                child: const Text('Ver dia a dia'),
              ),
          ],
        ),
        const SizedBox(height: AppTokens.p8),
        BalanceProjectionChart(
          current: summary.balance,
          points: points,
          obscure: obscure,
        ),
        const SizedBox(height: AppTokens.p8),
        if (drops)
          Row(
            children: [
              const Icon(Icons.circle, size: 8, color: Color(0xFFFBBF24)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  obscure
                      ? 'Menor saldo em ${formatDayMonth(lowest.date)}'
                      : 'Menor saldo: ${lowest.balance.brl} em ${formatDayMonth(lowest.date)}',
                  style: small,
                ),
              ),
            ],
          ),
        const Text(
          'Contas vencidas ou sem valor informado ficam fora da previsão.',
          style: TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ],
    );
  }
}

/// Primeiro carregamento com o desenho da tela, para nada pular de lugar.
class _StartSkeleton extends StatelessWidget {
  const _StartSkeleton();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    Widget block(double height, {double? width, double radius = 16}) => Align(
      alignment: Alignment.centerLeft,
      child: Container(
        height: height,
        width: width,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
    return Semantics(
      label: 'Carregando',
      child: _StartLayout(
        children: [
          block(44, width: 220, radius: 8),
          block(190, radius: AppTokens.r24),
          _Pair(first: block(220), second: block(220)),
          _Pair(first: block(180), second: block(180)),
        ],
      ),
    );
  }
}
