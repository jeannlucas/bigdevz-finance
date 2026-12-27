import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../core/dates.dart';
import '../../ui/widgets.dart';
import 'access_repository.dart';

/// Área do dono: libera o acesso de outras pessoas e mostra quem está usando.
class AccessScreen extends StatefulWidget {
  const AccessScreen({super.key});

  @override
  State<AccessScreen> createState() => _AccessScreenState();
}

class _AccessScreenState extends State<AccessScreen> {
  late final _repository = AccessRepository(context.read<ApiClient>());
  List<AccessUser>? _people;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final people = await _repository.list();
      if (mounted) setState(() => _people = people);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _invite() async {
    final result = await showDialog<(AccessUser, String)>(
      context: context,
      builder: (_) => _InviteDialog(repository: _repository),
    );
    if (result != null) await _show(result);
  }

  Future<void> _renew(AccessUser person) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _show(await _repository.renewPassword(person));
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
        await _load();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _show((AccessUser, String) result) async {
    if (!mounted) return;
    final (person, password) = result;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CredentialsDialog(
        person: person,
        password: password,
        link: _repository.inviteLink(person.email),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final people = _people;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pessoas com acesso'),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _error != null
          ? ErrorState(message: _error!, onRetry: _load)
          : people == null
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text(
                      'Cada pessoa tem os próprios espaços. Você vê só o acesso, nunca os dados dela.',
                    ),
                    const SizedBox(height: 16),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _invite,
                        icon: const Icon(Icons.person_add_alt_rounded),
                        label: const Text('Liberar acesso'),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (index, person) in people.indexed) ...[
                            if (index > 0)
                              const Divider(
                                height: 1,
                                indent: 16,
                                endIndent: 16,
                              ),
                            _PersonTile(
                              person: person,
                              onRenew: person.pending && !_busy
                                  ? () => _renew(person)
                                  : null,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _PersonTile extends StatelessWidget {
  const _PersonTile({required this.person, this.onRenew});

  final AccessUser person;
  final VoidCallback? onRenew;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final login = person.lastLoginAt;
    final seen = person.lastSeenAt;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            person.isOwner ? '${person.name} (você)' : person.name,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(person.email),
          const SizedBox(height: 6),
          Text(
            [
              if (person.expired)
                'Senha provisória vencida'
              else if (person.pending)
                login == null
                    ? 'Ainda não entrou'
                    : 'Entrou, mas não criou a senha',
              if (login != null) 'Último login: ${formatDateTimeBr(login)}',
              if (seen != null) 'Último uso: ${formatDateTimeBr(seen)}',
              if (!person.pending && login == null && seen == null)
                'Sem registro de acesso',
            ].join('\n'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (person.pending)
            TextButton(
              onPressed: onRenew,
              child: const Text('Gerar nova senha'),
            ),
        ],
      ),
    );
  }
}

class _InviteDialog extends StatefulWidget {
  const _InviteDialog({required this.repository});

  final AccessRepository repository;

  @override
  State<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<_InviteDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.repository.invite(
        name: _name.text.trim(),
        email: _email.text.trim(),
      );
      if (mounted) Navigator.of(context).pop(result);
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Liberar acesso'),
    content: SizedBox(
      width: 400,
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error case final error?) ...[
              FormErrorBanner(error),
              const SizedBox(height: 12),
            ],
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Nome'),
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              validator: (value) =>
                  (value ?? '').trim().length < 2 ? 'Informe o nome.' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'E-mail'),
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              onFieldSubmitted: (_) => _submit(),
              validator: (value) => (value ?? '').trim().contains('@')
                  ? null
                  : 'Informe o e-mail.',
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: _busy ? null : _submit,
        child: Text(_busy ? 'Aguarde…' : 'Gerar senha e link'),
      ),
    ],
  );
}

class _CredentialsDialog extends StatefulWidget {
  const _CredentialsDialog({
    required this.person,
    required this.password,
    required this.link,
  });

  final AccessUser person;
  final String password;
  final String link;

  @override
  State<_CredentialsDialog> createState() => _CredentialsDialogState();
}

class _CredentialsDialogState extends State<_CredentialsDialog> {
  String? _notice;

  Future<void> _copy() async {
    final expires = widget.person.passwordExpiresAt?.toLocal();
    final text = [
      'Seu acesso ao BigDev.Z Finance está liberado.',
      '',
      'Entre por aqui: ${widget.link}',
      'E-mail: ${widget.person.email}',
      'Senha provisória: ${widget.password}',
      '',
      if (expires != null)
        'Ela vale até ${formatDateBr(toApiDate(expires))}. No primeiro acesso, você cria a sua.',
    ].join('\n');
    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) setState(() => _notice = 'Convite copiado.');
    } on PlatformException {
      if (mounted) {
        setState(
          () => _notice = 'Não foi possível copiar. Selecione os dados acima.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text('Acesso de ${widget.person.name}'),
      content: SizedBox(
        width: 440,
        child: SelectionArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (label, value) in [
                ('Link', widget.link),
                ('E-mail', widget.person.email),
                ('Senha provisória', widget.password),
              ]) ...[
                Text(label, style: theme.textTheme.bodySmall),
                Text(
                  value,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              const Text(
                'A senha aparece só agora. Copie o convite e envie para a pessoa.',
              ),
              if (_notice case final notice?) ...[
                const SizedBox(height: 8),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    notice,
                    style: TextStyle(color: theme.colorScheme.primary),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fechar'),
        ),
        FilledButton.icon(
          onPressed: _copy,
          icon: const Icon(Icons.copy_rounded, size: 18),
          label: const Text('Copiar convite'),
        ),
      ],
    );
  }
}
