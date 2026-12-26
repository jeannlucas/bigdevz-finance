import 'package:bigdevz_finance/core/api_client.dart';
import 'package:bigdevz_finance/features/integrations/data/pluggy_models.dart';
import 'package:bigdevz_finance/features/integrations/data/pluggy_repository.dart';
import 'package:bigdevz_finance/features/integrations/presentation/pluggy_wizard_screen.dart';
import 'package:flutter/material.dart';

class PluggyManageScreen extends StatefulWidget {
  const PluggyManageScreen({
    super.key,
    required this.apiClient,
    required this.activeSpaceId,
    this.activeSpaceLabel,
  });

  final ApiClient apiClient;
  final int activeSpaceId;
  final String? activeSpaceLabel;

  @override
  State<PluggyManageScreen> createState() => _PluggyManageScreenState();
}

class _PluggyManageScreenState extends State<PluggyManageScreen> {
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
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível carregar as instituições vinculadas.';
        _loading = false;
      });
    }
  }

  Future<void> _syncItem(int itemId) async {
    setState(() => _syncing = true);
    try {
      final log = await _repo.syncItem(itemId);
      await _load();
      if (!mounted) return;
      final message = log.status == 'failed'
          ? 'Falha na sincronização. Nenhuma movimentação foi importada.'
          : log.transactionsImported > 0
          ? 'Importação concluída: ${log.transactionsImported} movimentação(ões) importada(s).'
          : 'Sincronização concluída. Nenhuma nova movimentação.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível importar os dados agora.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _openAddInstitution({String? initialItemId}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PluggyWizardScreen(
          apiClient: widget.apiClient,
          activeSpaceId: widget.activeSpaceId,
          activeSpaceLabel: widget.activeSpaceLabel,
          hasExistingConnection: true,
          initialItemId: initialItemId,
        ),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final items = _status?.items ?? [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Gerenciar Meu Pluggy'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Atualizar',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _load,
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              ),
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 880),
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        Text(
                          'Instituições e contas vinculadas',
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 44),
                          ),
                          onPressed: () => _openAddInstitution(),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Adicionar instituição'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (items.isEmpty)
                      Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(color: scheme.outlineVariant),
                        ),
                        child: const Padding(
                          padding: EdgeInsets.all(20),
                          child: Text(
                            'Nenhuma instituição vinculada ainda. Clique em "Adicionar instituição" para informar o Item ID.',
                          ),
                        ),
                      )
                    else
                      ...items.map((item) {
                        final title =
                            item.institutionName ??
                            'Instituição (${item.pluggyItemId})';
                        return Card(
                          elevation: 0,
                          margin: const EdgeInsets.only(bottom: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: scheme.outlineVariant),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.account_balance_rounded,
                                      color: scheme.primary,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        title,
                                        style: textTheme.titleMedium?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    Chip(
                                      label: Text(
                                        item.accountLinks.isEmpty
                                            ? 'Configuração pendente'
                                            : 'Vinculada',
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Contas e cartões vinculados: ${item.accountLinks.length}',
                                  style: textTheme.bodyMedium,
                                ),
                                if (item.lastSyncedAt != null)
                                  Text(
                                    'Última importação pelo Finance: ${formatBrDateTime(item.lastSyncedAt)}',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  children: [
                                    if (item.accountLinks.isEmpty)
                                      FilledButton.icon(
                                        onPressed: () => _openAddInstitution(
                                          initialItemId: item.pluggyItemId,
                                        ),
                                        icon: const Icon(Icons.link_rounded),
                                        label: const Text('Retomar vinculação'),
                                      )
                                    else
                                      OutlinedButton.icon(
                                        onPressed: _syncing
                                            ? null
                                            : () => _syncItem(item.id),
                                        icon: const Icon(Icons.sync_rounded),
                                        label: const Text('Sincronizar agora'),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                  ],
                ),
              ),
            ),
    );
  }
}
