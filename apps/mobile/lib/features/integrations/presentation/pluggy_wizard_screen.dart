import 'package:bigdevz_finance/core/api_client.dart';
import 'package:bigdevz_finance/core/dates.dart';
import 'package:bigdevz_finance/features/integrations/data/pluggy_models.dart';
import 'package:bigdevz_finance/features/integrations/data/pluggy_repository.dart';
import 'package:bigdevz_finance/features/integrations/presentation/external_link_opener.dart';
import 'package:bigdevz_finance/features/integrations/presentation/pluggy_inbox_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PluggyWizardScreen extends StatefulWidget {
  const PluggyWizardScreen({
    super.key,
    required this.apiClient,
    required this.activeSpaceId,
    this.activeSpaceLabel,
    this.hasExistingConnection = false,
    this.initialItemId,
  });

  final ApiClient apiClient;
  final int activeSpaceId;
  final String? activeSpaceLabel;
  final bool hasExistingConnection;
  final String? initialItemId;

  @override
  State<PluggyWizardScreen> createState() => _PluggyWizardScreenState();
}

class _PluggyWizardScreenState extends State<PluggyWizardScreen> {
  static const _stepTitles = ['Conexão', 'Credenciais', 'Contas', 'Conclusão'];

  late final PluggyRepository _repo;
  final _formKey = GlobalKey<FormState>();

  int _step = 0;
  bool _busy = false;
  bool _obscureSecret = true;
  String? _error;

  final _clientIdController = TextEditingController();
  final _clientSecretController = TextEditingController();
  final _itemIdController = TextEditingController();

  PluggyItemSummary? _registeredItem;
  List<PluggyDiscoveredAccount> _discoveredAccounts = [];
  final Set<String> _selectedAccountIds = {};
  List<Map<String, dynamic>> _localAccounts = [];
  List<Map<String, dynamic>> _localCards = [];
  bool _loadingLocalTargets = false;
  String? _localTargetsError;
  final Map<String, int> _selectedLocalAccountIds = {};
  PluggySyncLogSummary? _initialSyncLog;

  /// Contas criadas aqui: o saldo inicial delas vem do banco.
  final Set<int> _newAccountIds = {};
  _ImportPeriod _period = _ImportPeriod.month;

  @override
  void initState() {
    super.initState();
    _repo = PluggyRepository(widget.apiClient);
    if (widget.initialItemId != null) {
      _itemIdController.text = widget.initialItemId!;
      _step = 1;
    } else if (widget.hasExistingConnection) {
      _step = 1;
    }
  }

  @override
  void dispose() {
    _clientIdController.dispose();
    _clientSecretController.dispose();
    _itemIdController.dispose();
    super.dispose();
  }

  String get _spaceDisplay => widget.activeSpaceLabel ?? 'Espaço autorizado';

  bool get _allSelectedAccountsLinked =>
      _selectedAccountIds.isNotEmpty &&
      _selectedAccountIds.every(_selectedLocalAccountIds.containsKey);

  Future<void> _loadLocalAccounts() async {
    setState(() {
      _loadingLocalTargets = true;
      _localTargetsError = null;
    });
    try {
      final results = await Future.wait([
        widget.apiClient.get('/spaces/${widget.activeSpaceId}/accounts'),
        widget.apiClient.get('/spaces/${widget.activeSpaceId}/cards'),
      ]);
      final accountsRaw =
          (results[0]['data'] ?? results[0]['accounts']) as List<dynamic>? ??
          [];
      final cardsRaw =
          (results[1]['data'] ?? results[1]['cards']) as List<dynamic>? ?? [];
      if (!mounted) return;
      setState(() {
        _localAccounts = accountsRaw.whereType<Map<String, dynamic>>().toList();
        _localCards = cardsRaw.whereType<Map<String, dynamic>>().toList();
        _loadingLocalTargets = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _localTargetsError =
            'Não foi possível carregar suas contas e cartões do Finance.';
        _loadingLocalTargets = false;
      });
    }
  }

  Future<void> _launchExternalLink(String url) async {
    final opened = await openExternalUrl(url);
    if (opened || !mounted) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Não foi possível abrir automaticamente. Link copiado: $url',
        ),
      ),
    );
  }

  Future<void> _validateAndDiscover() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      if (!widget.hasExistingConnection) {
        await _repo.storeConnection(
          clientId: _clientIdController.text.trim(),
          clientSecret: _clientSecretController.text.trim(),
        );
      }
      if (!mounted) return;

      final result = await _repo.registerItem(_itemIdController.text.trim());
      await _loadLocalAccounts();
      if (!mounted) return;

      setState(() {
        _registeredItem = result.item;
        _discoveredAccounts = result.accounts;
        _selectedAccountIds
          ..clear()
          ..addAll(result.accounts.map((a) => a.pluggyAccountId));
        _selectedLocalAccountIds.clear();
        _step = 2;
        _busy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível validar suas credenciais ou o Item ID. Confira os dados informados e tente novamente.';
        _busy = false;
      });
    }
  }

  Future<void> _linkAndInitialSync() async {
    if (_registeredItem == null || _selectedAccountIds.isEmpty) return;

    setState(() {
      _step = 3;
      _busy = true;
      _error = null;
    });

    try {
      final links = _discoveredAccounts
          .where((a) => _selectedAccountIds.contains(a.pluggyAccountId))
          .map((a) {
            final isCredit = a.type == 'CREDIT';
            final selectedId = _selectedLocalAccountIds[a.pluggyAccountId];
            return {
              'pluggy_account_id': a.pluggyAccountId,
              'pluggy_account_name': a.name,
              'pluggy_account_type': isCredit ? 'CREDIT' : 'BANK',
              'space_id': widget.activeSpaceId,
              if (!isCredit) 'account_id': selectedId,
              if (isCredit) 'card_id': selectedId,
              'import_from_date': _period.from(DateTime.now()),
              if (!isCredit && _newAccountIds.contains(selectedId))
                'set_opening_balance': true,
            };
          })
          .toList();

      await _repo.linkAccounts(_registeredItem!.id, links);
      final syncLog = await _repo.syncItem(_registeredItem!.id);
      if (!mounted) return;

      setState(() {
        _initialSyncLog = syncLog;
        _busy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível concluir a vinculação ou a importação inicial. Você pode tentar novamente.';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Conectar Meu Pluggy')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            children: [
              _WizardProgressHeader(currentStep: _step, titles: _stepTitles),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  child: Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: scheme.outlineVariant),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: _buildCurrentStep(context),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentStep(BuildContext context) {
    switch (_step) {
      case 0:
        return _buildConnectionStep(context);
      case 1:
        return _buildCredentialsStep(context);
      case 2:
        return _buildAccountsStep(context);
      default:
        return _buildCompletionStep(context);
    }
  }

  Widget _buildConnectionStep(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Conecte suas instituições financeiras',
          style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          'Importe movimentações de contas bancárias e cartões de crédito com segurança. '
          'Nenhuma senha bancária é armazenada no BigDev.Z Finance.',
          style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 20),
        const _StepGuideItem(
          number: '1',
          text: 'Acesse sua conta no Meu Pluggy.',
        ),
        const _StepGuideItem(
          number: '2',
          text: 'Conecte a instituição financeira desejada.',
        ),
        const _StepGuideItem(
          number: '3',
          text: 'Retorne com suas credenciais de integração.',
        ),
        const SizedBox(height: 24),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            FilledButton.icon(
              onPressed: () => _launchExternalLink('https://meu.pluggy.ai'),
              icon: const Icon(Icons.open_in_new_rounded),
              label: const Text('Acessar Meu Pluggy'),
            ),
            OutlinedButton(
              onPressed: () => setState(() => _step = 1),
              child: const Text('Já tenho minhas credenciais'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCredentialsStep(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Configure sua conexão',
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Informe as credenciais obtidas no Meu Pluggy e no painel de desenvolvedor Pluggy para validar o acesso.',
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              TextButton.icon(
                onPressed: _busy
                    ? null
                    : () => _launchExternalLink('https://dashboard.pluggy.ai'),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Acessar painel de desenvolvedor Pluggy'),
              ),
              TextButton.icon(
                onPressed: _busy
                    ? null
                    : () => _launchExternalLink('https://meu.pluggy.ai'),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Acessar Meu Pluggy'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (!widget.hasExistingConnection) ...[
            TextFormField(
              controller: _clientIdController,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: 'Client ID',
                helperText: 'Disponível no painel de desenvolvedor Pluggy.',
                border: OutlineInputBorder(),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Informe o Client ID.'
                  : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _clientSecretController,
              enabled: !_busy,
              obscureText: _obscureSecret,
              decoration: InputDecoration(
                labelText: 'Client Secret',
                helperText: 'Chave privada da sua aplicação Pluggy. Mantida criptografada no servidor.',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  onPressed: () =>
                      setState(() => _obscureSecret = !_obscureSecret),
                  icon: Icon(
                    _obscureSecret
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  tooltip: _obscureSecret ? 'Mostrar' : 'Ocultar',
                ),
              ),
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Informe o Client Secret.'
                  : null,
            ),
            const SizedBox(height: 16),
          ],
          TextFormField(
            controller: _itemIdController,
            enabled: !_busy,
            decoration: const InputDecoration(
              labelText: 'Item ID',
              helperText: 'Identificador da instituição conectada no portal Meu Pluggy.',
              border: OutlineInputBorder(),
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Informe o Item ID.' : null,
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            _ErrorBanner(message: _error!),
          ],
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.icon(
                onPressed: _busy ? null : _validateAndDiscover,
                icon: _busy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.verified_user_outlined),
                label: Text(_busy ? 'Validando...' : 'Validar conexão'),
              ),
              TextButton(
                onPressed: _busy ? null : () => setState(() => _step = 0),
                child: const Text('Voltar'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showCreateLocalAccountDialog({
    required String pluggyAccountId,
    required bool isCredit,
    required String suggestedName,
  }) async {
    final nameController = TextEditingController(text: suggestedName);
    final dueDayController = TextEditingController();
    final dialogFormKey = GlobalKey<FormState>();

    final created = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isCredit ? 'Criar cartão no Finance' : 'Criar conta no Finance',
        ),
        content: Form(
          key: dialogFormKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameController,
                decoration: InputDecoration(
                  labelText: isCredit ? 'Nome do cartão' : 'Nome da conta',
                  border: const OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Informe o nome.' : null,
              ),
              if (isCredit) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: dueDayController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Dia de vencimento (1 a 31)',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    final parsed = int.tryParse((v ?? '').trim());
                    if (parsed == null || parsed < 1 || parsed > 31) {
                      return 'Informe um dia válido entre 1 e 31.';
                    }
                    return null;
                  },
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () async {
              if (!(dialogFormKey.currentState?.validate() ?? false)) return;
              final name = nameController.text.trim();
              try {
                final Map<String, dynamic> res;
                if (isCredit) {
                  final dueDay = int.parse(dueDayController.text.trim());
                  res = await widget.apiClient.post(
                    '/spaces/${widget.activeSpaceId}/cards',
                    {'name': name, 'due_day': dueDay},
                  );
                } else {
                  res = await widget.apiClient.post(
                    '/spaces/${widget.activeSpaceId}/accounts',
                    {
                      'name': name,
                      // O valor real chega do banco na primeira importação.
                      'opening_balance': '0.00',
                      'opening_balance_date': toApiDate(DateTime.now()),
                    },
                  );
                }
                if (!ctx.mounted) return;
                final payload =
                    (res['data'] ?? res['account'] ?? res['card'] ?? res)
                        as Map<String, dynamic>;
                Navigator.pop(ctx, payload);
              } catch (e) {
                if (!ctx.mounted) return;
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(content: Text('Não foi possível cadastrar: $e')),
                );
              }
            },
            child: const Text('Cadastrar'),
          ),
        ],
      ),
    );
    nameController.dispose();
    dueDayController.dispose();

    if (created != null && mounted) {
      await _loadLocalAccounts();
      final createdId = created['id'];
      if (createdId is int) {
        setState(() {
          _selectedLocalAccountIds[pluggyAccountId] = createdId;
          if (!isCredit) _newAccountIds.add(createdId);
        });
      }
    }
  }

  Widget _buildAccountsStep(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Selecione suas contas',
          style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          'Espaço autorizado: $_spaceDisplay',
          style: textTheme.bodyMedium?.copyWith(
            color: scheme.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 16),
        if (_discoveredAccounts.isEmpty)
          const Text('Nenhuma conta ou cartão foi encontrado para este item.')
        else
          ..._discoveredAccounts.map((acc) {
            final selected = _selectedAccountIds.contains(acc.pluggyAccountId);
            final isCredit = acc.type == 'CREDIT';
            return Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: selected ? scheme.primary : scheme.outlineVariant,
                ),
              ),
              child: Column(
                children: [
                  CheckboxListTile(
                    value: selected,
                    onChanged: _busy
                        ? null
                        : (v) {
                            setState(() {
                              if (v == true) {
                                _selectedAccountIds.add(acc.pluggyAccountId);
                              } else {
                                _selectedAccountIds.remove(acc.pluggyAccountId);
                                _selectedLocalAccountIds.remove(
                                  acc.pluggyAccountId,
                                );
                              }
                            });
                          },
                    secondary: Icon(
                      isCredit
                          ? Icons.credit_card_rounded
                          : Icons.account_balance_rounded,
                      color: scheme.primary,
                    ),
                    title: Text(acc.name),
                    subtitle: Text(
                      isCredit || acc.balance == null
                          ? (isCredit ? 'Cartão de crédito' : 'Conta bancária')
                          : 'Saldo no banco: ${acc.balance!.brl}',
                    ),
                  ),
                  if (selected)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Builder(
                        builder: (context) {
                          if (_loadingLocalTargets) {
                            return const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  SizedBox(width: 10),
                                  Text('Carregando contas e cartões...'),
                                ],
                              ),
                            );
                          }

                          if (_localTargetsError != null) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _localTargetsError!,
                                  style: TextStyle(color: scheme.error),
                                ),
                                const SizedBox(height: 6),
                                TextButton.icon(
                                  onPressed: _loadLocalAccounts,
                                  icon: const Icon(Icons.refresh_rounded),
                                  label: const Text('Tentar novamente'),
                                ),
                              ],
                            );
                          }

                          final targets = isCredit
                              ? _localCards
                              : _localAccounts;

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (targets.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Text(
                                    isCredit
                                        ? 'Nenhum cartão cadastrado neste espaço. Crie um abaixo para vincular.'
                                        : 'Nenhuma conta cadastrada neste espaço. Crie uma abaixo para vincular.',
                                    style: textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                )
                              else
                                DropdownButtonFormField<int>(
                                  initialValue:
                                      _selectedLocalAccountIds[acc
                                          .pluggyAccountId],
                                  decoration: InputDecoration(
                                    labelText: isCredit
                                        ? 'Vincular cartão existente'
                                        : 'Vincular conta existente',
                                    border: const OutlineInputBorder(),
                                  ),
                                  items: targets.map((local) {
                                    final id = local['id'] as int;
                                    final name =
                                        (local['name'] ??
                                                (isCredit
                                                    ? 'Cartão #$id'
                                                    : 'Conta #$id'))
                                            .toString();
                                    return DropdownMenuItem<int>(
                                      value: id,
                                      child: Text(name),
                                    );
                                  }).toList(),
                                  onChanged: _busy
                                      ? null
                                      : (val) {
                                          setState(() {
                                            if (val != null) {
                                              _selectedLocalAccountIds[acc
                                                      .pluggyAccountId] =
                                                  val;
                                            }
                                          });
                                        },
                                ),
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  onPressed: _busy
                                      ? null
                                      : () => _showCreateLocalAccountDialog(
                                          pluggyAccountId: acc.pluggyAccountId,
                                          isCredit: isCredit,
                                          suggestedName: acc.name,
                                        ),
                                  icon: const Icon(Icons.add_rounded, size: 18),
                                  label: Text(
                                    isCredit
                                        ? 'Criar cartão no Finance'
                                        : 'Criar conta no Finance',
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                ],
              ),
            );
          }),
        if (_selectedAccountIds.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Trazer movimentos de quando?',
            style: textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final period in _ImportPeriod.values)
                ChoiceChip(
                  label: Text(period.label),
                  selected: period == _period,
                  onSelected: _busy
                      ? null
                      : (_) => setState(() => _period = period),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Conta criada agora começa com o saldo do banco nessa data. '
            'Conta que já existe só recebe movimentos a partir da abertura dela.',
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Resumo: ${_selectedAccountIds.length} conta(s)/cartão(ões) selecionado(s) para $_spaceDisplay.',
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          _ErrorBanner(message: _error!),
        ],
        const SizedBox(height: 20),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            FilledButton.icon(
              onPressed: _busy || !_allSelectedAccountsLinked
                  ? null
                  : _linkAndInitialSync,
              icon: const Icon(Icons.download_done_rounded),
              label: const Text('Conectar e importar'),
            ),
            TextButton(
              onPressed: _busy ? null : () => setState(() => _step = 1),
              child: const Text('Voltar'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCompletionStep(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;

    if (_busy) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Importando movimentações...',
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          const LinearProgressIndicator(),
          const SizedBox(height: 12),
          Text(
            'Aguarde enquanto sincronizamos suas contas e preparamos a conciliação.',
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    if (_error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Atenção na importação',
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          _ErrorBanner(message: _error!),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _linkAndInitialSync,
            child: const Text('Tentar novamente'),
          ),
        ],
      );
    }

    final log = _initialSyncLog;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.check_circle_rounded, color: scheme.primary, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Conexão concluída',
                style: textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_registeredItem != null)
          Text(
            'Instituição: ${_registeredItem!.institutionName ?? _registeredItem!.pluggyItemId}',
            style: textTheme.bodyMedium,
          ),
        Text(
          'Contas e cartões vinculados: ${_selectedAccountIds.length}',
          style: textTheme.bodyMedium,
        ),
        if (log != null) ...[
          const SizedBox(height: 8),
          Text(
            'Movimentações importadas: ${log.transactionsImported}',
            style: textTheme.bodyMedium,
          ),
          Text(
            'Falta conferir cada uma para entrar no Finance.',
            style: textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 24),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            FilledButton.icon(
              onPressed: () {
                Navigator.pushReplacement(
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
              label: const Text('Conferir agora'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Gerenciar integração'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Concluir'),
            ),
          ],
        ),
      ],
    );
  }
}

enum _ImportPeriod {
  today('Só de hoje em diante'),
  week('Últimos 7 dias'),
  month('Desde o início do mês'),
  days30('Últimos 30 dias');

  const _ImportPeriod(this.label);

  final String label;

  String from(DateTime now) => toApiDate(switch (this) {
    today => now,
    week => DateTime(now.year, now.month, now.day - 7),
    month => DateTime(now.year, now.month),
    days30 => DateTime(now.year, now.month, now.day - 30),
  });
}

class _WizardProgressHeader extends StatelessWidget {
  const _WizardProgressHeader({
    required this.currentStep,
    required this.titles,
  });

  final int currentStep;
  final List<String> titles;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final isCompact = MediaQuery.sizeOf(context).width < 600;

    if (isCompact) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Etapa ${currentStep + 1} de ${titles.length}: ${titles[currentStep]}',
              style: textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: (currentStep + 1) / titles.length),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      child: Row(
        children: [
          for (var i = 0; i < titles.length; i++) ...[
            if (i > 0)
              Expanded(
                child: Divider(
                  color: i <= currentStep
                      ? scheme.primary
                      : scheme.outlineVariant,
                  thickness: 2,
                ),
              ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: i <= currentStep
                      ? scheme.primary
                      : scheme.surfaceContainerHighest,
                  foregroundColor: i <= currentStep
                      ? scheme.onPrimary
                      : scheme.onSurfaceVariant,
                  child: Text(
                    '${i + 1}',
                    style: textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: i <= currentStep
                          ? scheme.onPrimary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  titles[i],
                  style: textTheme.labelLarge?.copyWith(
                    fontWeight: i == currentStep
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: i <= currentStep
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _StepGuideItem extends StatelessWidget {
  const _StepGuideItem({required this.number, required this.text});

  final String number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          CircleAvatar(
            radius: 12,
            backgroundColor: scheme.primaryContainer,
            foregroundColor: scheme.onPrimaryContainer,
            child: Text(
              number,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: scheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}
