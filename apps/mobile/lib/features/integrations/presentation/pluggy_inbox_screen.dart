import 'package:bigdevz_finance/core/api_client.dart';
import 'package:bigdevz_finance/features/integrations/data/pluggy_models.dart';
import 'package:bigdevz_finance/features/integrations/data/pluggy_repository.dart';
import 'package:flutter/material.dart';

class PluggyInboxScreen extends StatefulWidget {
  const PluggyInboxScreen({
    super.key,
    required this.apiClient,
    required this.spaceId,
  });

  final ApiClient apiClient;
  final int spaceId;

  @override
  State<PluggyInboxScreen> createState() => _PluggyInboxScreenState();
}

class _PluggyInboxScreenState extends State<PluggyInboxScreen> {
  late final PluggyRepository _repo;
  String _selectedStatus = 'pending';
  String _typeFilter = 'all';
  String _searchQuery = '';
  bool _loading = true;
  int? _busyTxId;
  String? _error;
  List<PluggyImportedTxItem> _items = [];
  Map<String, int> _summary = const {};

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
      final res = await _repo.fetchInbox(
        widget.spaceId,
        status: _selectedStatus,
      );
      if (!mounted) return;
      setState(() {
        _summary = res.summary;
        _items = res.items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível carregar as movimentações: $e';
        _loading = false;
      });
    }
  }

  Future<void> _reconcile(PluggyImportedTxItem tx) async {
    setState(() => _busyTxId = tx.id);
    try {
      await _repo.reconcileTransaction(
        widget.spaceId,
        tx.id,
        action: 'create_movement',
      );
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Lançamento criado e movimentação conciliada.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Não foi possível conciliar: $e')));
    } finally {
      if (mounted) setState(() => _busyTxId = null);
    }
  }

  Future<void> _ignore(PluggyImportedTxItem tx) async {
    setState(() => _busyTxId = tx.id);
    try {
      await _repo.ignoreTransaction(widget.spaceId, tx.id);
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Movimentação ignorada.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Não foi possível ignorar: $e')));
    } finally {
      if (mounted) setState(() => _busyTxId = null);
    }
  }

  String _formatDate(String iso) {
    final datePart = iso.length >= 10 ? iso.substring(0, 10) : iso;
    final parts = datePart.split('-');
    if (parts.length == 3 &&
        parts[0].length == 4 &&
        parts[1].length == 2 &&
        parts[2].length == 2) {
      return '${parts[2]}/${parts[1]}/${parts[0]}';
    }
    return iso;
  }

  String _formatAmount(PluggyImportedTxItem tx) {
    final clean = tx.rawAmountText.replaceFirst('-', '').trim();
    final formatted = clean.replaceAll('.', ',');
    final prefix = tx.type == 'credit' ? '+' : '-';
    return '$prefix R\$ $formatted';
  }

  String _formatStatus(String status) {
    switch (status.toUpperCase()) {
      case 'POSTED':
        return 'Efetivada';
      case 'PENDING':
        return 'Aguardando efetivação';
      default:
        return status;
    }
  }

  List<PluggyImportedTxItem> get _filteredItems {
    return _items.where((tx) {
      if (_typeFilter != 'all' && tx.type != _typeFilter) return false;
      if (_searchQuery.isNotEmpty &&
          !tx.description.toLowerCase().contains(_searchQuery.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = _filteredItems;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Conciliação Meu Pluggy'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Atualizar',
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                child: SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'pending',
                      label: Text(
                        'Pendentes (${_summary['pending_count'] ?? 0})',
                      ),
                    ),
                    ButtonSegment(
                      value: 'review',
                      label: Text('Revisão (${_summary['review_count'] ?? 0})'),
                    ),
                    ButtonSegment(
                      value: 'reconciled',
                      label: Text(
                        'Conciliadas (${_summary['reconciled_count'] ?? 0})',
                      ),
                    ),
                    const ButtonSegment(
                      value: 'ignored',
                      label: Text('Ignoradas'),
                    ),
                  ],
                  selected: {_selectedStatus},
                  onSelectionChanged: (values) {
                    setState(() => _selectedStatus = values.first);
                    _load();
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        decoration: const InputDecoration(
                          hintText: 'Buscar por descrição...',
                          prefixIcon: Icon(Icons.search_rounded),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (v) =>
                            setState(() => _searchQuery = v.trim()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      value: _typeFilter,
                      items: const [
                        DropdownMenuItem(value: 'all', child: Text('Todas')),
                        DropdownMenuItem(
                          value: 'credit',
                          child: Text('Entradas'),
                        ),
                        DropdownMenuItem(value: 'debit', child: Text('Saídas')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _typeFilter = v);
                      },
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, textAlign: TextAlign.center),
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
                    : items.isEmpty
                    ? const Center(
                        child: Text('Nenhuma movimentação nesta fila.'),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final tx = items[index];
                          final isBusy = _busyTxId == tx.id;
                          final canReconcile =
                              tx.inboxStatus == 'pending' &&
                              tx.pluggyStatus == 'POSTED';
                          final amountColor = tx.type == 'credit'
                              ? Colors.green.shade700
                              : scheme.error;

                          return Card(
                            elevation: 0,
                            margin: const EdgeInsets.only(bottom: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(color: scheme.outlineVariant),
                            ),
                            child: ListTile(
                              title: Text(tx.description),
                              subtitle: Text(
                                '${_formatDate(tx.postedAt)} • ${_formatStatus(tx.pluggyStatus)}'
                                '${tx.originalCurrencyCode != null ? ' • Original: ${tx.originalRawAmountText} ${tx.originalCurrencyCode}' : ''}',
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _formatAmount(tx),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: amountColor,
                                    ),
                                  ),
                                  if (isBusy) ...[
                                    const SizedBox(width: 12),
                                    const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  ] else if (canReconcile) ...[
                                    const SizedBox(width: 8),
                                    IconButton(
                                      tooltip: 'Criar lançamento e conciliar',
                                      icon: const Icon(
                                        Icons.check_circle_outline,
                                      ),
                                      onPressed: () => _reconcile(tx),
                                    ),
                                    IconButton(
                                      tooltip: 'Ignorar',
                                      icon: const Icon(
                                        Icons.visibility_off_outlined,
                                      ),
                                      onPressed: () => _ignore(tx),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
