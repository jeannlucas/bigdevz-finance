import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api_client.dart';
import '../../ui/app_icons.dart';
import '../../ui/widgets.dart';
import '../auth/auth_models.dart';
import '../integrations/data/pluggy_repository.dart';
import '../integrations/presentation/integrations_screen.dart';
import '../integrations/presentation/pluggy_inbox_screen.dart';

/// Entrada da conferência: o que veio pela conexão com o banco ou, sem conta
/// conectada neste espaço, o caminho para conectar.
class BankCheckScreen extends StatefulWidget {
  const BankCheckScreen({super.key, required this.space});

  final Space space;

  @override
  State<BankCheckScreen> createState() => _BankCheckScreenState();
}

class _BankCheckScreenState extends State<BankCheckScreen> {
  late Future<({bool connected, bool available})> _status = _load();

  @override
  void didUpdateWidget(BankCheckScreen old) {
    super.didUpdateWidget(old);
    if (old.space.id != widget.space.id) _status = _load();
  }

  Future<({bool connected, bool available})> _load() async {
    final status = await PluggyRepository(context.read<ApiClient>())
        .fetchStatus();
    return (
      connected: status.items.any(
        (item) => item.accountLinks.any(
          (link) => link.spaceId == widget.space.id && link.accountId != null,
        ),
      ),
      available: status.enabled && status.allowedForUser,
    );
  }

  void _reload() => setState(() => _status = _load());

  Future<void> _connect() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => IntegrationsScreen(
          apiClient: context.read<ApiClient>(),
          activeSpaceId: widget.space.id,
          activeSpaceLabel: widget.space.name,
        ),
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _status,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        final error = snapshot.error;
        return ErrorState(
          message: error is ApiException
              ? error.message
              : 'Não foi possível abrir a conferência.',
          onRetry: _reload,
        );
      }
      final status = snapshot.data!;
      if (status.connected) {
        return PluggyInboxScreen(
          key: ValueKey(widget.space.id),
          apiClient: context.read<ApiClient>(),
          spaceId: widget.space.id,
        );
      }
      return status.available
          ? EmptyState(
              icon: AppIcons.wallet,
              title: 'Nenhum banco conectado',
              message:
                  'Conecte uma conta deste espaço para conferir os movimentos.',
              action: FilledButton(
                onPressed: _connect,
                child: const Text('Conectar banco'),
              ),
            )
          : const EmptyState(
              icon: AppIcons.wallet,
              title: 'Conexão indisponível',
              message:
                  'A conexão com o banco não está liberada para o seu usuário.',
            );
    },
  );
}
