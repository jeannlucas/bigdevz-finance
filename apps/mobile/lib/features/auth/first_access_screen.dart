import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../ui/app_brand.dart';
import '../../ui/widgets.dart';
import 'password_rules.dart';
import 'session_controller.dart';

/// Primeiro acesso com senha provisória: a pessoa cria a própria senha.
class FirstAccessScreen extends StatefulWidget {
  const FirstAccessScreen({super.key});

  @override
  State<FirstAccessScreen> createState() => _FirstAccessScreenState();
}

class _FirstAccessScreenState extends State<FirstAccessScreen> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<SessionController>().createPassword(
        password: _password.text,
        confirmation: _confirmation.text,
      );
    } on ApiException catch (error) {
      if (mounted) {
        setState(() => _error = error.fieldErrors['password'] ?? error.message);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: BrandSymbol(size: 56)),
                      const SizedBox(height: 24),
                      Text(
                        'Crie sua senha',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Olá, ${session.user?.name ?? ''}. Só você vai saber esta senha.',
                      ),
                      const SizedBox(height: 20),
                      if (_error case final error?) ...[
                        FormErrorBanner(error),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _password,
                        decoration: const InputDecoration(
                          labelText: 'Nova senha',
                          helperText: passwordRequirement,
                          helperMaxLines: 2,
                          errorMaxLines: 2,
                        ),
                        obscureText: true,
                        autofillHints: const [AutofillHints.newPassword],
                        textInputAction: TextInputAction.next,
                        validator: validateNewPassword,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _confirmation,
                        decoration: const InputDecoration(
                          labelText: 'Confirme a nova senha',
                        ),
                        obscureText: true,
                        autofillHints: const [AutofillHints.newPassword],
                        onFieldSubmitted: (_) => _submit(),
                        validator: (value) => value != _password.text
                            ? 'As senhas precisam ser iguais.'
                            : null,
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: Text(
                          _busy ? 'Aguarde…' : 'Criar senha e entrar',
                        ),
                      ),
                      TextButton(
                        onPressed: _busy ? null : session.logout,
                        child: const Text('Sair'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
