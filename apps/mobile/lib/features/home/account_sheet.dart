import 'package:flutter/material.dart';

import '../../ui/app_icons.dart';
import '../../ui/app_tokens.dart';
import '../auth/auth_models.dart';
import 'side_menu.dart';

/// Escolhas do menu do avatar, no celular.
sealed class AccountAction {
  const AccountAction();
}

class EditProfileAction extends AccountAction {
  const EditProfileAction();
}

class LogoutAction extends AccountAction {
  const LogoutAction();
}

class OpenDestinationAction extends AccountAction {
  const OpenDestinationAction(this.tab);

  final int tab;
}

/// Menu do avatar no celular: o que não cabe na barra inferior.
Future<AccountAction?> showAccountSheet(
  BuildContext context, {
  required AppUser? user,
  required Space space,
}) {
  return showModalBottomSheet<AccountAction>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      void close(AccountAction action) => Navigator.of(context).pop(action);

      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppTokens.p8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: UserAvatar(user: user, size: 32),
                title: Text(
                  UserAvatar.nameOf(user),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                trailing: Text(
                  'Editar perfil',
                  style: TextStyle(color: scheme.primary),
                ),
                onTap: () => close(const EditProfileAction()),
              ),
              const Divider(height: 1),
              for (final destination in [
                cardsDestination,
                ...planningDestinations,
                settingsDestination,
              ])
                if (HomeTab.isAllowed(destination.tab, space))
                  ListTile(
                    leading: AppIcon(destination.icon),
                    title: Text(destination.label),
                    subtitle: destination.hint == null
                        ? null
                        : Text(destination.hint!),
                    onTap: () => close(OpenDestinationAction(destination.tab)),
                  ),
              const Divider(height: 1),
              ListTile(
                leading: AppIcon(AppIcons.logout, color: scheme.error),
                title: Text('Sair', style: TextStyle(color: scheme.error)),
                onTap: () => close(const LogoutAction()),
              ),
            ],
          ),
        ),
      );
    },
  );
}
