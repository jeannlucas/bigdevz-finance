import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../ui/app_icons.dart';
import '../../ui/app_tokens.dart';
import '../agreements/agreement_modal.dart';
import '../alerts/alerts_repository.dart';
import '../auth/session_controller.dart';
import '../payables/payable_modal.dart';
import '../settings/preferences_controller.dart';
import '../summary/summary.dart';

/// Abre o painel de notificações: ao lado no computador, tela cheia no celular.
Future<void> showNotificationsModal(
  BuildContext context, {
  SpaceSummary? summary,
  required void Function(int tab, {String? filter}) onNavigate,
}) {
  final themes = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context, rootNavigator: true).context,
  );
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Fechar notificações',
    barrierColor: Colors.black54,
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220),
    pageBuilder: (_, _, _) => themes.wrap(
      _NotificationsPanel(
        initialSummary: summary,
        onNavigate: onNavigate,
        // As janelas de pagar e receber abrem sobre a tela, não sobre o painel.
        hostContext: context,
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

class _NotificationsPanel extends StatefulWidget {
  const _NotificationsPanel({
    required this.initialSummary,
    required this.onNavigate,
    required this.hostContext,
  });

  final BuildContext hostContext;
  final SpaceSummary? initialSummary;
  final void Function(int tab, {String? filter}) onNavigate;

  @override
  State<_NotificationsPanel> createState() => _NotificationsPanelState();
}

class _NotificationsPanelState extends State<_NotificationsPanel> {
  late SpaceSummary? _summary = widget.initialSummary;
  List<AlertItem> _alerts = [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    SessionController? session;
    try {
      session = Provider.of<SessionController?>(context, listen: false);
    } catch (_) {}

    final space = session?.activeSpace;
    if (space == null) {
      if (mounted) {
        setState(() => _loading = false);
      }
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      SummaryRepository? summaryRepo;
      AlertsRepository? alertsRepo;
      try {
        summaryRepo = Provider.of<SummaryRepository?>(context, listen: false);
      } catch (_) {}
      try {
        alertsRepo = Provider.of<AlertsRepository?>(context, listen: false);
      } catch (_) {}

      final summary = summaryRepo != null
          ? await summaryRepo.load(space.id)
          : _summary;
      List<AlertItem> alerts = [];
      if (alertsRepo != null) {
        try {
          final res = await alertsRepo.list(space.id);
          alerts = res.alerts;
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _summary = summary;
          _alerts = alerts;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Não foi possível carregar as notificações.';
        });
      }
    }
  }

  Future<void> _markAsRead(AlertItem item) async {
    SessionController? session;
    try {
      session = Provider.of<SessionController?>(context, listen: false);
    } catch (_) {}
    final space = session?.activeSpace;
    if (space == null) return;

    try {
      final repo = Provider.of<AlertsRepository?>(context, listen: false);
      if (repo == null) return;
      await repo.read(space.id, item.key);
      if (!mounted) return;
      setState(() {
        final idx = _alerts.indexWhere((a) => a.key == item.key);
        if (idx >= 0) {
          _alerts[idx] = _alerts[idx].copyWith(isRead: true);
        }
      });
      session?.dataChanged();
    } catch (_) {}
  }

  Future<void> _dismiss(AlertItem item) async {
    SessionController? session;
    try {
      session = Provider.of<SessionController?>(context, listen: false);
    } catch (_) {}
    final space = session?.activeSpace;
    if (space == null) return;

    try {
      final repo = Provider.of<AlertsRepository?>(context, listen: false);
      if (repo == null) return;
      await repo.dismiss(space.id, item.key);
      if (!mounted) return;
      setState(() {
        _alerts.removeWhere((a) => a.key == item.key);
      });
      session?.dataChanged();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Aviso dispensado. O vencimento continua na agenda.'),
          duration: Duration(seconds: 2),
        ),
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summary = _summary;

    return Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        width: MediaQuery.sizeOf(context).width >= 640 ? 420 : double.infinity,
        height: double.infinity,
        child: Material(
          color: theme.colorScheme.surface,
          child: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Notificações e Vencimentos',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.of(context).pop(),
                        tooltip: 'Fechar',
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(child: _buildBody(context, theme, summary)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Fecha o painel e abre a conta do aviso, pronta para resolver.
  void _resolve(AlertItem alert) {
    final host = widget.hostContext;
    final space = Provider.of<SessionController?>(
      context,
      listen: false,
    )?.activeSpace;
    final agreementId = alert.agreementId;
    Navigator.of(context).pop();
    if (space == null || !host.mounted) return;

    if (!alert.isReceivable) {
      showPayableModal(
        host,
        space: space,
        payableId: alert.targetId,
        initialPaying: !alert.isAwaitingAmount,
      );
    } else if (agreementId != null) {
      showAgreementModal(
        host,
        space: space,
        agreementId: agreementId,
        initialInstallmentId: alert.targetId,
      );
    } else {
      widget.onNavigate(2, filter: 'overdue');
    }
  }

  Widget _buildAlerts(ThemeData theme) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Diferença em dias de calendário, sem efeito de horário de verão.
    int daysTo(AlertItem alert) {
      final due = alert.dueDate == null ? today : parseApiDate(alert.dueDate!);
      return DateTime.utc(
        due.year,
        due.month,
        due.day,
      ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    }

    final groups = [
      ('Atrasadas', _alerts.where((alert) => daysTo(alert) < 0)),
      ('Hoje', _alerts.where((alert) => daysTo(alert) == 0)),
      ('Próximas', _alerts.where((alert) => daysTo(alert) > 0)),
    ];
    final obscure =
        Provider.of<PreferencesController?>(context)?.obscureValues ?? false;

    return ListView(
      padding: const EdgeInsets.only(bottom: AppTokens.p24),
      children: [
        for (final (title, alerts) in groups)
          if (alerts.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(
                '$title (${alerts.length})',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: title == 'Atrasadas'
                      ? theme.colorScheme.error
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            for (final alert in alerts)
              _AlertRow(
                key: ValueKey(alert.key),
                alert: alert,
                days: daysTo(alert),
                obscure: obscure,
                onResolve: () => _resolve(alert),
                onRead: alert.isRead ? null : () => _markAsRead(alert),
                onDismiss: () => _dismiss(alert),
              ),
          ],
      ],
    );
  }

  Widget _buildBody(
    BuildContext context,
    ThemeData theme,
    SpaceSummary? summary,
  ) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(AppTokens.p32),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(AppTokens.p16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            const SizedBox(height: AppTokens.p12),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(140, 44)),
              onPressed: _load,
              child: const Text('Tentar novamente'),
            ),
          ],
        ),
      );
    }

    // Se temos alertas granulares na nova API de alertas
    if (_alerts.isNotEmpty) {
      return _buildAlerts(theme);
    }

    if (summary == null) {
      return _buildCleanState(theme);
    }

    final hasPayablesOverdue = summary.payables.overdueCount > 0;
    final hasAgreementsOverdue = summary.overdueInstallments > 0;
    final hasAwaitingAmount = summary.payables.awaitingAmountCount > 0;
    final hasNext30Days = summary.payables.dueNext30DaysTotal.cents > 0;

    final hasAnyNotification =
        hasPayablesOverdue ||
        hasAgreementsOverdue ||
        hasAwaitingAmount ||
        hasNext30Days;

    if (!hasAnyNotification) {
      return _buildCleanState(theme);
    }

    return ListView(
      padding: const EdgeInsets.all(AppTokens.p16),
      children: [
        if (hasPayablesOverdue) ...[
          _NotificationCard(
            icon: AppIcons.alert,
            iconColor: AppTokens.expense,
            title: 'Contas a pagar vencidas',
            description:
                '${summary.payables.overdueCount} conta(s) em atraso somando ${summary.payables.overdueTotal.brl}',
            actionLabel: 'Ver contas a pagar',
            isCritical: true,
            onAction: () {
              Navigator.of(context).pop();
              widget.onNavigate(3, filter: 'overdue');
            },
          ),
          const SizedBox(height: AppTokens.p12),
        ],
        if (hasAgreementsOverdue) ...[
          _NotificationCard(
            icon: AppIcons.alert,
            iconColor: AppTokens.expense,
            title: 'Contas a receber vencidas',
            description:
                '${summary.overdueInstallments} parcela(s) em atraso aguardando recebimento',
            actionLabel: 'Ver a receber',
            isCritical: true,
            onAction: () {
              Navigator.of(context).pop();
              widget.onNavigate(2, filter: 'overdue');
            },
          ),
          const SizedBox(height: AppTokens.p12),
        ],
        if (hasAwaitingAmount) ...[
          _NotificationCard(
            icon: AppIcons.clock,
            iconColor: Colors.amber.shade700,
            title: 'Faturas pendentes',
            description:
                '${summary.payables.awaitingAmountCount} conta(s) de cartão/recorrência aguardando valor',
            actionLabel: 'Ver faturas',
            isCritical: false,
            onAction: () {
              Navigator.of(context).pop();
              widget.onNavigate(3, filter: 'awaiting_amount');
            },
          ),
          const SizedBox(height: AppTokens.p12),
        ],
        if (hasNext30Days) ...[
          _NotificationCard(
            icon: AppIcons.calendar,
            iconColor: theme.colorScheme.primary,
            title: 'Próximos vencimentos a pagar',
            description:
                'Total de ${summary.payables.dueNext30DaysTotal.brl} a vencer nos próximos 30 dias',
            actionLabel: 'Ver agenda',
            isCritical: false,
            onAction: () {
              Navigator.of(context).pop();
              widget.onNavigate(3, filter: 'next_30_days');
            },
          ),
        ],
      ],
    );
  }

  Widget _buildCleanState(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.p16,
        vertical: AppTokens.p24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(AppTokens.p16),
            decoration: BoxDecoration(
              color: AppTokens.income.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const AppIcon(
              AppIcons.check,
              size: 32,
              color: AppTokens.income,
            ),
          ),
          const SizedBox(height: AppTokens.p16),
          Text(
            'Tudo em dia!',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: AppTokens.p8),
          Text(
            'Nenhum vencimento atrasado ou pendência crítica no momento.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

extension on AlertItem {
  bool get isReceivable => type.startsWith('installment');
  bool get isAwaitingAmount => type == 'awaiting_amount';
}

/// Um aviso: o que é, para quando, quanto e o botão que resolve.
class _AlertRow extends StatelessWidget {
  const _AlertRow({
    super.key,
    required this.alert,
    required this.days,
    required this.obscure,
    required this.onResolve,
    required this.onRead,
    required this.onDismiss,
  });

  final AlertItem alert;
  final int days;
  final bool obscure;
  final VoidCallback onResolve;
  final VoidCallback? onRead;
  final VoidCallback onDismiss;

  String get _when => switch (days) {
    -1 => 'Venceu ontem',
    < 0 => 'Venceu há ${-days} dias',
    0 => 'Vence hoje',
    1 => 'Vence amanhã',
    _ => 'Vence em $days dias',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = days < 0
        ? scheme.error
        : days == 0
        ? AppTokens.warning
        : scheme.primary;
    final Money? amount = alert.amount;
    final detail = alert.isAwaitingAmount
        ? '$_when, falta informar o valor'
        : alert.isReceivable
        ? 'A receber. $_when'
        : _when;

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: color.withValues(alpha: 0.12),
              child: AppIcon(
                alert.isReceivable ? AppIcons.moneyIn : AppIcons.moneyOut,
                size: 16,
                color: color,
              ),
            ),
            const SizedBox(width: AppTokens.p12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            alert.name ?? alert.title,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: alert.isRead
                                  ? FontWeight.w500
                                  : FontWeight.w700,
                              color: alert.isRead
                                  ? scheme.onSurfaceVariant
                                  : scheme.onSurface,
                            ),
                          ),
                        ),
                        if (amount != null && !alert.isAwaitingAmount) ...[
                          const SizedBox(width: AppTokens.p8),
                          Text(
                            obscure ? r'R$ ••••••••' : amount.brl,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: days < 0 ? scheme.error : scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppTokens.p4),
                  Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton(
                            onPressed: onResolve,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 36),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                            ),
                            child: Text(
                              alert.isAwaitingAmount
                                  ? 'Informar valor'
                                  : alert.isReceivable
                                  ? 'Receber'
                                  : 'Pagar',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                      if (onRead != null)
                        IconButton(
                          tooltip: 'Marcar como lido',
                          icon: const Icon(Icons.done_rounded, size: 18),
                          onPressed: onRead,
                        )
                      else
                        Text('Lido', style: theme.textTheme.labelSmall),
                      IconButton(
                        tooltip: 'Dispensar aviso',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: onDismiss,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Resumo por grupo, usado quando a lista de avisos não está disponível.
class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.description,
    required this.actionLabel,
    required this.isCritical,
    required this.onAction,
  });

  final List<List<dynamic>> icon;
  final Color iconColor;
  final String title;
  final String description;
  final String actionLabel;
  final bool isCritical;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: isCritical ? iconColor.withValues(alpha: 0.08) : null,
      child: ListTile(
        leading: AppIcon(icon, color: iconColor, size: 20),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(description),
            const SizedBox(height: AppTokens.p4),
            Text(
              actionLabel,
              style: TextStyle(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        onTap: onAction,
      ),
    );
  }
}
