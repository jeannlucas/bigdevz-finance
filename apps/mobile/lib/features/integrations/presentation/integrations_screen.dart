import 'package:bigdevz_finance/core/api_client.dart';
import 'package:bigdevz_finance/features/integrations/data/pluggy_models.dart';
import 'package:bigdevz_finance/features/integrations/data/pluggy_repository.dart';
import 'package:bigdevz_finance/features/integrations/presentation/pluggy_inbox_screen.dart';
import 'package:bigdevz_finance/features/integrations/presentation/pluggy_manage_screen.dart';
import 'package:bigdevz_finance/features/integrations/presentation/pluggy_wizard_screen.dart';
import 'package:flutter/material.dart';

class IntegrationsScreen extends StatefulWidget {
  const IntegrationsScreen({
    super.key,
    required this.apiClient,
    required this.activeSpaceId,
    this.activeSpaceLabel,
  });

  final ApiClient apiClient;
  final int activeSpaceId;
  final String? activeSpaceLabel;

  @override
  State<IntegrationsScreen> createState() => _IntegrationsScreenState();
}

class _IntegrationsScreenState extends State<IntegrationsScreen> {
  late final PluggyRepository _repo;
  PluggyStatusResponse? _status;
  bool _loading = true;
  bool _syncing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = PluggyRepository(widget.apiClient);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final status = await _repo.fetchStatus();
      if (!mounted) return;
      setState(() {
        _status = status;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível carregar o status das integrações.';
        _loading = false;
      });
    }
  }

  Future<void> _syncAll() async {
    final items = _status?.items ?? [];
    if (items.isEmpty) return;

    setState(() => _syncing = true);
    try {
      final logs = [for (final item in items) await _repo.syncItem(item.id)];
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(pluggyImportMessage(logs))));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is ApiException
                ? e.message
                : 'Não foi possível importar os dados agora.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _disconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Desconectar Meu Pluggy'),
        content: const Text(
          'Suas credenciais e tokens serão removidos imediatamente. '
          'O histórico financeiro e conciliações anteriores serão preservados.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Desconectar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    await _repo.revokeConnection();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Integrações'),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
              ? Center(child: Text(_error!))
              : _buildContent(context),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final status = _status!;
    final available = status.enabled && status.allowedForUser;
    final connected =
        available && status.connection != null && status.connection!.isActive;
    final totalLinks = status.items.fold<int>(
      0,
      (sum, i) => sum + i.accountLinks.length,
    );
    final lastLog = status.syncLogs.isNotEmpty ? status.syncLogs.first : null;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final String statusLabel;
    final Color statusBg;
    final Color statusFg;
    if (!available) {
      statusLabel = 'Integração indisponível';
      statusBg = scheme.surfaceContainerHighest;
      statusFg = scheme.onSurfaceVariant;
    } else if (_syncing) {
      statusLabel = 'Importando';
      statusBg = scheme.primaryContainer;
      statusFg = scheme.onPrimaryContainer;
    } else if (connected && lastLog?.status == 'failed') {
      statusLabel = 'Falha na importação';
      statusBg = scheme.errorContainer;
      statusFg = scheme.onErrorContainer;
    } else if (connected && totalLinks == 0) {
      statusLabel = 'Configuração pendente';
      statusBg = scheme.tertiaryContainer;
      statusFg = scheme.onTertiaryContainer;
    } else if (connected) {
      statusLabel = 'Conectado';
      statusBg = scheme.primaryContainer;
      statusFg = scheme.onPrimaryContainer;
    } else {
      statusLabel = 'Não conectado';
      statusBg = scheme.secondaryContainer;
      statusFg = scheme.onSecondaryContainer;
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Integrações financeiras',
              style: textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Conecte suas instituições financeiras e acompanhe suas movimentações em um só lugar.',
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: scheme.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.account_balance_rounded,
                            color: scheme.onPrimaryContainer,
                            size: 26,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Meu Pluggy',
                                style: textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Integração bancária',
                                style: textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: statusBg,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            statusLabel,
                            style: textTheme.labelMedium?.copyWith(
                              color: statusFg,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Conecte suas contas bancárias e cartões de crédito para importar movimentações com segurança e agilizar sua conciliação financeira.',
                      style: textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 14),
                    const _BenefitItem(
                      text: 'Importação de movimentações bancárias',
                    ),
                    const _BenefitItem(
                      text: 'Integração com cartões de crédito',
                    ),
                    const _BenefitItem(
                      text: 'Atualização automática a cada 24 horas',
                    ),
                    const _BenefitItem(
                      text: 'Conciliação financeira simplificada',
                    ),
                    if (status.items.isNotEmpty) ...[
                      const Divider(height: 28),
                      Text(
                        'Instituições conectadas: ${status.items.map((e) => displayInstitutionName(e.institutionName, e.pluggyItemId)).join(', ')}',
                        style: textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Contas e cartões vinculados: $totalLinks',
                        style: textTheme.bodyMedium,
                      ),
                      if (status.items.first.lastSyncedAt != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Última importação pelo Finance: ${formatBrDateTime(status.items.first.lastSyncedAt)}',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                    if (lastLog != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Última importação: '
                        '${lastLog.transactionsImported} importadas, '
                        '${lastLog.pendingCount} pendentes, '
                        '${lastLog.reviewCount} em revisão.',
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (connected) ...[
                      const SizedBox(height: 8),
                      Text(
                        pluggyRefreshNotice,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        if (available)
                          FilledButton.icon(
                            onPressed: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => connected
                                      ? PluggyManageScreen(
                                          apiClient: widget.apiClient,
                                          activeSpaceId: widget.activeSpaceId,
                                          activeSpaceLabel:
                                              widget.activeSpaceLabel,
                                        )
                                      : PluggyWizardScreen(
                                          apiClient: widget.apiClient,
                                          activeSpaceId: widget.activeSpaceId,
                                          activeSpaceLabel:
                                              widget.activeSpaceLabel,
                                        ),
                                ),
                              );
                              await _load();
                            },
                            icon: Icon(connected ? Icons.tune : Icons.link),
                            label: Text(
                              !connected
                                  ? 'Conectar Meu Pluggy'
                                  : totalLinks == 0
                                  ? 'Concluir configuração'
                                  : 'Gerenciar',
                            ),
                          ),
                        if (connected) ...[
                          OutlinedButton.icon(
                            onPressed: _syncing || totalLinks == 0
                                ? null
                                : _syncAll,
                            icon: _syncing
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.sync),
                            label: const Text('Importar agora'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => PluggyInboxScreen(
                                    apiClient: widget.apiClient,
                                    spaceId: widget.activeSpaceId,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.inbox_outlined),
                            label: const Text('Conciliação'),
                          ),
                          TextButton.icon(
                            onPressed: _disconnect,
                            icon: const Icon(Icons.link_off),
                            label: const Text('Desconectar'),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Icon(
                          Icons.lock_outline_rounded,
                          size: 16,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Integração somente para leitura. Você mantém controle total das contas conectadas e pode desconectar a qualquer momento.',
                            style: textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BenefitItem extends StatelessWidget {
  const _BenefitItem({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Icon(
            Icons.check_circle_outline_rounded,
            size: 18,
            color: scheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}
