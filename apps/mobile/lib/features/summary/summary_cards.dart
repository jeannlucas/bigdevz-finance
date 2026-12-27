import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/text_formatters.dart';
import '../../ui/app_icons.dart';
import '../../ui/app_tokens.dart';
import '../accounts/account.dart';
import '../accounts/bank_catalog.dart';
import '../alerts/alert_row.dart';
import '../alerts/alerts_repository.dart';
import '../categories/category.dart';
import 'summary.dart';

String _mask(Money value, bool obscure) => obscure ? r'R$ ••••' : value.brl;

/// Cartão com título e ação opcional, base de todos os blocos do Início.
class SummaryCard extends StatelessWidget {
  const SummaryCard({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });

  final String title;
  final Widget? trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(AppTokens.p16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppTokens.p8,
            runSpacing: AppTokens.p4,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: AppTokens.p8),
          child,
        ],
      ),
    ),
  );
}

class _CardLink extends StatelessWidget {
  const _CardLink(this.label, this.onPressed);

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      minimumSize: const Size(0, 36),
      padding: const EdgeInsets.symmetric(horizontal: AppTokens.p8),
    ),
    child: Text(label),
  );
}

/// Convite para conferir o que chegou do banco.
class BankCheckCard extends StatelessWidget {
  const BankCheckCard({super.key, required this.count, required this.onOpen});

  final int count;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.p16),
          child: Row(
            children: [
              AppIcon(AppIcons.reconcile, color: theme.colorScheme.primary),
              const SizedBox(width: AppTokens.p12),
              Expanded(
                child: Text(
                  count == 1
                      ? '1 movimento do banco para conferir'
                      : '$count movimentos do banco para conferir',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.p8),
              Text(
                'Conferir',
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// O que está atrasado ou vence nos próximos dias, com ação direta.
class AttentionCard extends StatelessWidget {
  const AttentionCard({
    super.key,
    required this.alerts,
    required this.overdueCount,
    required this.obscure,
    required this.onResolve,
    required this.onOpenAll,
  });

  static const _visible = 4;

  final List<AlertItem> alerts;

  /// Contas vencidas do espaço, inclusive as de aviso dispensado.
  final int overdueCount;
  final bool obscure;
  final ValueChanged<AlertItem> onResolve;
  final VoidCallback onOpenAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final urgent = alerts.where((alert) => alert.daysToDue <= 7).toList()
      ..sort((a, b) => a.daysToDue.compareTo(b.daysToDue));

    return SummaryCard(
      title: 'Precisa da sua atenção',
      trailing: alerts.isEmpty
          ? null
          : _CardLink('Ver todos (${alerts.length})', onOpenAll),
      child: urgent.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: AppTokens.p12),
              child: Row(
                children: [
                  if (overdueCount == 0) ...[
                    const AppIcon(AppIcons.check, color: AppTokens.income),
                    const SizedBox(width: AppTokens.p12),
                  ],
                  Expanded(
                    child: Text(
                      overdueCount == 0
                          ? 'Tudo em dia. Nenhum aviso para os próximos 7 dias.'
                          : 'Nenhum aviso ativo. Você dispensou o aviso de '
                                '$overdueCount ${overdueCount == 1 ? 'conta vencida' : 'contas vencidas'}.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                for (final (index, alert) in urgent.take(_visible).indexed) ...[
                  if (index > 0) const Divider(height: 1),
                  AlertRow(
                    key: ValueKey('attention_${alert.key}'),
                    alert: alert,
                    obscure: obscure,
                    onResolve: () => onResolve(alert),
                  ),
                ],
              ],
            ),
    );
  }
}

/// Entradas, saídas e resultado do mês, com os seis últimos meses em barras.
class MonthResultCard extends StatelessWidget {
  const MonthResultCard({
    super.key,
    required this.months,
    required this.obscure,
    required this.onOpenStatement,
  });

  final List<MonthResult> months;
  final bool obscure;
  final VoidCallback onOpenStatement;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final inColor = dark ? AppTokens.chartInDark : AppTokens.chartInLight;
    final current = months.last;
    final name = monthName(int.parse(current.month.substring(5)));

    Widget figure(
      String label,
      Money value, {
      Color? key,
      bool net = false,
    }) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (key != null) ...[
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: key,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              '${net && !obscure && value.cents > 0 ? '+ ' : ''}${_mask(value, obscure)}',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: net && !obscure && value.isNegative
                    ? theme.colorScheme.error
                    : null,
              ),
            ),
          ),
        ],
      ),
    );

    return SummaryCard(
      title: 'Resultado de $name',
      trailing: _CardLink('Ver extrato', onOpenStatement),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              figure('Entrou', current.inflow, key: inColor),
              const SizedBox(width: AppTokens.p8),
              figure('Saiu', current.outflow, key: AppTokens.chartOut),
              const SizedBox(width: AppTokens.p8),
              figure('Sobrou', current.net, net: true),
            ],
          ),
          const SizedBox(height: AppTokens.p16),
          _MonthBars(months: months, obscure: obscure, inColor: inColor),
        ],
      ),
    );
  }
}

class _MonthBars extends StatelessWidget {
  const _MonthBars({
    required this.months,
    required this.obscure,
    required this.inColor,
  });

  static const _height = 150.0;
  static const _labelHeight = 28.0;

  final List<MonthResult> months;
  final bool obscure;
  final Color inColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final peak = months.fold(
      1,
      (top, m) => math.max(top, math.max(m.inflow.cents, m.outflow.cents)),
    );

    BarChartRodData rod(Money value, Color color) => BarChartRodData(
      // Valor pequeno continua visível ao lado de um mês muito maior.
      toY: value.cents <= 0 ? 0 : math.max(value.cents.toDouble(), peak * 0.02),
      width: 12,
      borderRadius: BorderRadius.circular(6),
      gradient: LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [color.withValues(alpha: 0.65), color],
      ),
      // Trilho claro: mês sem movimento não parece um buraco.
      backDrawRodData: BackgroundBarChartRodData(
        show: true,
        toY: peak.toDouble(),
        color: muted.withValues(alpha: 0.08),
      ),
    );

    return SizedBox(
      height: _height,
      child: Stack(
        children: [
          Positioned.fill(
            bottom: _labelHeight,
            child: ExcludeSemantics(
              child: BarChart(
                BarChartData(
                  minY: 0,
                  maxY: peak.toDouble(),
                  alignment: BarChartAlignment.spaceAround,
                  barTouchData: const BarTouchData(enabled: false),
                  titlesData: const FlTitlesData(show: false),
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  barGroups: [
                    for (final (index, month) in months.indexed)
                      BarChartGroupData(
                        x: index,
                        barsSpace: 4,
                        barRods: [
                          rod(month.inflow, inColor),
                          rod(month.outflow, AppTokens.chartOut),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
          // Detalhe do mês pelo mouse, pelo toque e pelo leitor de tela.
          Row(
            children: [
              for (final (index, month) in months.indexed)
                Expanded(
                  child: Tooltip(
                    triggerMode: TooltipTriggerMode.tap,
                    message:
                        '${monthName(int.parse(month.month.substring(5)))} de ${month.month.substring(0, 4)}\n'
                        'Entrou ${_mask(month.inflow, obscure)}\n'
                        'Saiu ${_mask(month.outflow, obscure)}\n'
                        'Sobrou ${_mask(month.net, obscure)}',
                    child: Container(
                      color: Colors.transparent,
                      alignment: Alignment.bottomCenter,
                      child: Text(
                        monthName(int.parse(month.month.substring(5)))
                            .substring(0, 3),
                        textScaler: MediaQuery.textScalerOf(context)
                            .clamp(maxScaleFactor: 1.4),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: index == months.length - 1
                              ? FontWeight.w700
                              : null,
                          color: muted,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

typedef CommitmentLine = ({
  String label,
  String value,
  bool alert,
  VoidCallback onTap,
});

/// Total em aberto e os recortes que levam direto à lista filtrada.
class CommitmentsCard extends StatelessWidget {
  const CommitmentsCard({
    super.key,
    required this.title,
    required this.total,
    required this.lines,
    required this.onOpen,
  });

  final String title;
  final String total;
  final List<CommitmentLine> lines;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SummaryCard(
      title: title,
      trailing: _CardLink('Ver lista', onOpen),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              total,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            'em aberto, não altera o saldo',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppTokens.p8),
          for (final line in lines)
            InkWell(
              onTap: line.onTap,
              borderRadius: BorderRadius.circular(AppTokens.r8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        line.label,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: line.alert
                              ? theme.colorScheme.error
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppTokens.p8),
                    Text(
                      line.value,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: line.alert ? theme.colorScheme.error : null,
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Barra fina proporcional ao maior valor da lista.
class _ShareBar extends StatelessWidget {
  const _ShareBar({required this.share, required this.color});

  final double share;
  final Color color;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: ColoredBox(
      color: color.withValues(alpha: 0.14),
      child: SizedBox(
        height: 6,
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft,
          widthFactor: share.clamp(0, 1),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Saldo de cada conta, inclusive as negativas, comparado pela barra.
class AccountsBalanceCard extends StatelessWidget {
  const AccountsBalanceCard({
    super.key,
    required this.accounts,
    required this.accountsCount,
    required this.obscure,
    required this.onOpen,
  });

  static const _visible = 5;

  final List<Account> accounts;
  final int accountsCount;
  final bool obscure;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sorted =
        accounts.where((a) => !a.isArchived || a.balance.cents != 0).toList()
          ..sort((a, b) => b.balance.cents.compareTo(a.balance.cents));
    // Negativas sempre aparecem, mesmo que a lista precise ser cortada.
    final negative = sorted.where((a) => a.balance.isNegative).toList();
    final positive = sorted.where((a) => !a.balance.isNegative).toList();
    final room = (_visible - negative.length).clamp(1, _visible);
    final shown = [...positive.take(room), ...negative];
    final hidden = sorted.length - shown.length;
    final peak = shown.fold(
      1,
      (top, a) => a.balance.cents.abs() > top ? a.balance.cents.abs() : top,
    );

    return SummaryCard(
      title: 'Onde está seu dinheiro',
      trailing: accountsCount == 0 ? null : _CardLink('Ver contas', onOpen),
      child: accountsCount == 0
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Cadastre uma conta com o saldo que ela tem hoje para '
                  'começar a acompanhar.',
                ),
                const SizedBox(height: AppTokens.p12),
                FilledButton.tonal(
                  onPressed: onOpen,
                  child: const Text('Cadastre a primeira conta'),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (shown.isEmpty)
                  Text(
                    '$accountsCount ${accountsCount == 1 ? 'conta cadastrada' : 'contas cadastradas'}',
                  ),
                for (final account in shown)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      children: [
                        _BankMark(account: account),
                        const SizedBox(width: AppTokens.p12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      toFinancialUpper(account.name),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                            color: theme.colorScheme.onSurface,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: AppTokens.p8),
                                  Text(
                                    _mask(account.balance, obscure),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color:
                                          account.balance.isNegative && !obscure
                                          ? theme.colorScheme.error
                                          : theme.colorScheme.onSurface,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              _ShareBar(
                                share: account.balance.cents.abs() / peak,
                                color: account.balance.isNegative
                                    ? theme.colorScheme.error
                                    : theme.colorScheme.primary,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (hidden > 0)
                  Text(
                    'e mais $hidden ${hidden == 1 ? 'conta' : 'contas'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
    );
  }
}

class _BankMark extends StatelessWidget {
  const _BankMark({required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) {
    final bank = BankCatalog.resolveForAccount(account);
    if (bank == null) {
      return const SizedBox.square(
        dimension: 28,
        child: Center(child: AppIcon(AppIcons.wallet, size: 18)),
      );
    }
    return Container(
      width: 28,
      height: 28,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTokens.r8),
        border: Border.all(color: Colors.black.withValues(alpha: 0.08)),
      ),
      child: Image.asset(bank.assetPath, fit: BoxFit.contain),
    );
  }
}

/// O que entrou ou saiu no mês por categoria, com a composição de cada uma.
class CategoryBreakdownCard extends StatefulWidget {
  const CategoryBreakdownCard({
    super.key,
    required this.categories,
    required this.obscure,
  });

  final CategoriesSummary categories;
  final bool obscure;

  @override
  State<CategoryBreakdownCard> createState() => _CategoryBreakdownCardState();
}

class _CategoryBreakdownCardState extends State<CategoryBreakdownCard> {
  bool _showExpenses = true;
  final Set<int> _expanded = {};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final items = _showExpenses
        ? widget.categories.expenses
        : widget.categories.incomes;
    final total = items.fold(0, (sum, item) => sum + item.totalCents);

    Widget line(CategorySummaryItem item, int whole, {bool nested = false}) {
      final percent = whole > 0 ? (item.totalCents * 100 / whole).round() : 0;
      return Row(
        children: [
          Icon(
            Category.iconToMaterial(item.icon),
            size: nested ? 14 : 18,
            color: item.colorValue,
          ),
          const SizedBox(width: AppTokens.p8),
          Expanded(
            child: Text(
              toFinancialUpper(
                nested && item.isDirect ? '${item.name} (direto)' : item.name,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: nested
                  ? secondary
                  : theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface,
                    ),
            ),
          ),
          const SizedBox(width: AppTokens.p8),
          Text('$percent%', style: secondary),
          const SizedBox(width: AppTokens.p8),
          Text(
            _mask(item.total, widget.obscure),
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ],
      );
    }

    return SummaryCard(
      title: 'Categorias do mês',
      trailing: SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: true, label: Text('Despesas')),
          ButtonSegment(value: false, label: Text('Receitas')),
        ],
        selected: {_showExpenses},
        onSelectionChanged: (value) =>
            setState(() => _showExpenses = value.first),
        style: const ButtonStyle(
          visualDensity: VisualDensity.compact,
          textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12)),
        ),
      ),
      child: items.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: AppTokens.p12),
              child: Text(
                _showExpenses
                    ? 'Nenhuma despesa paga neste mês.'
                    : 'Nenhuma receita recebida neste mês.',
                style: secondary,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in items) ...[
                  InkWell(
                    borderRadius: BorderRadius.circular(AppTokens.r8),
                    onTap: item.composition.isEmpty
                        ? null
                        : () => setState(
                            () => _expanded.contains(item.id)
                                ? _expanded.remove(item.id)
                                : _expanded.add(item.id),
                          ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          line(item, total),
                          const SizedBox(height: 5),
                          _ShareBar(
                            share: item.totalCents / items.first.totalCents,
                            color: item.colorValue,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_expanded.contains(item.id))
                    for (final part in item.composition)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(26, 3, 0, 5),
                        child: line(part, item.totalCents, nested: true),
                      ),
                ],
              ],
            ),
    );
  }
}
