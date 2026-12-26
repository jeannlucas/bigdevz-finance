import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../core/token_storage.dart';
import '../auth/session_controller.dart';
import 'account.dart';

enum AccountUse { payment, receipt }

/// Última conta usada em pagamentos e em recebimentos, por usuário e espaço,
/// guardada neste aparelho. É só uma sugestão: falha de leitura ou gravação
/// nunca impede o lançamento.
class LastUsedAccount {
  const LastUsedAccount(this._storage);

  final SessionStorage _storage;

  static String _key(int userId, int spaceId, AccountUse use) =>
      'last_account.$userId.$spaceId.${use.name}';

  /// Conta sugerida, se ainda estiver entre as [active].
  static Future<int?> suggest(
    BuildContext context,
    int spaceId,
    AccountUse use,
    List<Account> active,
  ) async {
    final store = context.read<LastUsedAccount?>();
    final userId = context.read<SessionController>().user?.id;
    if (store == null || userId == null) return null;
    try {
      final id = int.tryParse(
        await store._storage.read(_key(userId, spaceId, use)) ?? '',
      );
      return active.any((account) => account.id == id) ? id : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> remember(
    BuildContext context,
    int spaceId,
    AccountUse use,
    int accountId,
  ) async {
    final store = context.read<LastUsedAccount?>();
    final userId = context.read<SessionController>().user?.id;
    if (store == null || userId == null) return;
    try {
      await store._storage.write(_key(userId, spaceId, use), '$accountId');
    } catch (_) {
      // Sugestão perdida; o lançamento já foi registrado.
    }
  }
}
