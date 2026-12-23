import 'package:bigdevz_finance/core/api_client.dart';
import 'package:flutter/material.dart';

class FinancialInstitutionsScreen extends StatefulWidget {
  const FinancialInstitutionsScreen({
    super.key,
    required this.apiClient,
    required this.activeSpaceId,
    this.activeSpaceLabel,
  });

  final ApiClient apiClient;
  final int activeSpaceId;
  final String? activeSpaceLabel;

  @override
  State<FinancialInstitutionsScreen> createState() =>
      _FinancialInstitutionsScreenState();
}

class _FinancialInstitutionsScreenState
    extends State<FinancialInstitutionsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _institutions = [];
  List<Map<String, dynamic>> _accounts = [];
  List<Map<String, dynamic>> _cards = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final results = await Future.wait([
        widget.apiClient.get('/spaces/${widget.activeSpaceId}/institutions'),
        widget.apiClient.get('/spaces/${widget.activeSpaceId}/accounts'),
        widget.apiClient.get('/spaces/${widget.activeSpaceId}/cards'),
      ]);

      if (!mounted) return;
      setState(() {
        _institutions = ((results[0]['data'] as List<dynamic>?) ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
        _accounts = ((results[1]['data'] as List<dynamic>?) ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
        _cards = ((results[2]['data'] as List<dynamic>?) ?? [])
            .whereType<Map<String, dynamic>>()
            .toList();
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível carregar as instituições financeiras.';
        _loading = false;
      });
    }
  }

  Future<void> _showInstitutionDialog({Map<String, dynamic>? existing}) async {
    final nameController = TextEditingController(
      text: (existing?['name'] ?? '').toString(),
    );
    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          existing == null ? 'Nova instituição' : 'Editar instituição',
        ),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: nameController,
            decoration: const InputDecoration(
              labelText: 'Nome da instituição (ex.: Mercado Pago)',
              border: OutlineInputBorder(),
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Informe o nome.' : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () async {
              if (!(formKey.currentState?.validate() ?? false)) return;
              final name = nameController.text.trim();
              try {
                if (existing == null) {
                  await widget.apiClient.post(
                    '/spaces/${widget.activeSpaceId}/institutions',
                    {'name': name},
                  );
                } else {
                  await widget.apiClient.patch(
                    '/spaces/${widget.activeSpaceId}/institutions/${existing['id']}',
                    {'name': name},
                  );
                }
                if (!ctx.mounted) return;
                Navigator.pop(ctx, true);
              } catch (e) {
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(
                  ctx,
                ).showSnackBar(SnackBar(content: Text('Erro ao salvar: $e')));
              }
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    nameController.dispose();

    if (saved == true) {
      await _load();
    }
  }

  Future<void> _showAttachExistingDialog(int institutionId) async {
    int? selectedAccountId;
    int? selectedCardId;

    final unlinkedAccounts = _accounts
        .where((a) => a['financial_institution_id'] == null)
        .toList();
    final unlinkedCards = _cards
        .where((c) => c['financial_institution_id'] == null)
        .toList();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Associar conta ou cartão existente'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (unlinkedAccounts.isNotEmpty)
                DropdownButtonFormField<int>(
                  initialValue: selectedAccountId,
                  decoration: const InputDecoration(
                    labelText: 'Conta bancária',
                    border: OutlineInputBorder(),
                  ),
                  items: unlinkedAccounts
                      .map(
                        (a) => DropdownMenuItem<int>(
                          value: a['id'] as int,
                          child: Text((a['name'] ?? '').toString()),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setDialogState(() => selectedAccountId = v),
                ),
              if (unlinkedAccounts.isNotEmpty && unlinkedCards.isNotEmpty)
                const SizedBox(height: 12),
              if (unlinkedCards.isNotEmpty)
                DropdownButtonFormField<int>(
                  initialValue: selectedCardId,
                  decoration: const InputDecoration(
                    labelText: 'Cartão de crédito',
                    border: OutlineInputBorder(),
                  ),
                  items: unlinkedCards
                      .map(
                        (c) => DropdownMenuItem<int>(
                          value: c['id'] as int,
                          child: Text((c['name'] ?? '').toString()),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setDialogState(() => selectedCardId = v),
                ),
              if (unlinkedAccounts.isEmpty && unlinkedCards.isEmpty)
                const Text(
                  'Todas as contas e cartões deste espaço já estão associados.',
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Fechar'),
            ),
            if (unlinkedAccounts.isNotEmpty || unlinkedCards.isNotEmpty)
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
                onPressed: (selectedAccountId == null && selectedCardId == null)
                    ? null
                    : () async {
                        await widget.apiClient.post(
                          '/spaces/${widget.activeSpaceId}/institutions/$institutionId/attach',
                          {
                            'account_id': ?selectedAccountId,
                            'card_id': ?selectedCardId,
                          },
                        );
                        if (!ctx.mounted) return;
                        Navigator.pop(ctx, true);
                      },
                child: const Text('Associar'),
              ),
          ],
        ),
      ),
    );

    if (saved == true) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Instituições Financeiras'),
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
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!),
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    onPressed: _load,
                    child: const Text('Tentar novamente'),
                  ),
                ],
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
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.activeSpaceLabel ?? 'Espaço autorizado',
                              style: textTheme.labelLarge?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              'Bancos e produtos agrupados',
                              style: textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 44),
                          ),
                          onPressed: () => _showInstitutionDialog(),
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('Nova instituição'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (_institutions.isEmpty)
                      Card(
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(color: scheme.outlineVariant),
                        ),
                        child: const Padding(
                          padding: EdgeInsets.all(20),
                          child: Text(
                            'Nenhuma instituição cadastrada ainda. Cadastre uma instituição para agrupar suas contas bancárias e cartões.',
                          ),
                        ),
                      )
                    else
                      ..._institutions.map((inst) {
                        final instId = inst['id'] as int;
                        final accounts =
                            (inst['accounts'] as List<dynamic>? ?? [])
                                .whereType<Map<String, dynamic>>()
                                .toList();
                        final cards = (inst['cards'] as List<dynamic>? ?? [])
                            .whereType<Map<String, dynamic>>()
                            .toList();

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
                                        (inst['name'] ?? '').toString(),
                                        style: textTheme.titleMedium?.copyWith(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      onPressed: () => _showInstitutionDialog(
                                        existing: inst,
                                      ),
                                      icon: const Icon(Icons.edit_outlined),
                                      tooltip: 'Editar instituição',
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                if (accounts.isEmpty && cards.isEmpty)
                                  Text(
                                    'Nenhum produto associado ainda.',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ...accounts.map(
                                  (a) => ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: const Icon(
                                      Icons.account_balance_wallet_outlined,
                                    ),
                                    title: Text((a['name'] ?? '').toString()),
                                    subtitle: const Text('Conta bancária'),
                                  ),
                                ),
                                ...cards.map(
                                  (c) => ListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    leading: const Icon(
                                      Icons.credit_card_rounded,
                                    ),
                                    title: Text((c['name'] ?? '').toString()),
                                    subtitle: Text(
                                      'Cartão de crédito · Vencimento dia ${c['due_day']}',
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          _showAttachExistingDialog(instId),
                                      icon: const Icon(Icons.link_rounded),
                                      label: const Text(
                                        'Associar conta ou cartão',
                                      ),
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
