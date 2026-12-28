import 'package:flutter/material.dart';

import '../../ui/app_brand.dart';
import '../../ui/app_tokens.dart';
import 'device_controller.dart';

/// Oferece o que falta neste celular: primeiro instalar e, no app instalado,
/// receber notificações. Cada convite aparece uma única vez.
Future<void> showDeviceInvites(
  BuildContext context,
  DeviceController device,
) async {
  if (await device.shouldInviteInstall()) {
    await device.installInviteSeen();
    if (context.mounted) await showInstallInvite(context, device);
  } else if (await device.shouldInvitePush()) {
    await device.pushInviteSeen();
    if (context.mounted) await _showPushInvite(context, device);
  }
}

Future<void> showInstallInvite(BuildContext context, DeviceController device) {
  final oneTap = device.canInstall;
  return _showInvite(
    context,
    title: 'Coloque o Finance na tela inicial',
    body: 'Abra com um toque, em tela cheia, como qualquer aplicativo.',
    steps: oneTap
        ? const []
        : device.isIos
        ? const [
            (Icons.ios_share_rounded, 'Toque em Compartilhar no navegador'),
            (Icons.add_box_outlined, 'Escolha "Adicionar à Tela de Início"'),
          ]
        : const [
            (Icons.more_vert_rounded, 'Abra o menu do navegador'),
            (
              Icons.add_to_home_screen_rounded,
              'Escolha "Adicionar à tela inicial" ou "Instalar"',
            ),
          ],
    note: device.isIos && !oneTap
        ? 'Ao abrir pelo atalho, entre na sua conta mais uma vez.'
        : null,
    action: oneTap ? ('Adicionar agora', device.install) : null,
  );
}

Future<void> _showPushInvite(BuildContext context, DeviceController device) =>
    _showInvite(
      context,
      title: 'Quer que o Finance te avise?',
      body:
          'Você recebe um lembrete quando uma conta vencer ou quando chegar '
          'movimento do banco, mesmo com o aplicativo fechado.',
      action: ('Ativar notificações', device.enable),
      errorOf: () => device.error,
    );

Future<void> _showInvite(
  BuildContext context, {
  required String title,
  required String body,
  List<(IconData, String)> steps = const [],
  String? note,
  (String, Future<bool> Function())? action,
  String? Function()? errorOf,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  constraints: const BoxConstraints(maxWidth: 480),
  builder: (sheet) {
    final theme = Theme.of(sheet);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(child: BrandSymbol(size: 56, padding: 6)),
          const SizedBox(height: AppTokens.p16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppTokens.p8),
          Text(
            body,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppTokens.p16),
          for (final (index, (icon, text)) in steps.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(icon, color: theme.colorScheme.primary),
              title: Text('${index + 1}. $text'),
            ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppTokens.p8),
              child: Text(note, style: theme.textTheme.bodySmall),
            ),
          if (action case (final label, final run)) ...[
            FilledButton(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                Navigator.of(sheet).pop();
                if (await run()) return;
                final error = errorOf?.call();
                if (error != null) {
                  messenger.showSnackBar(SnackBar(content: Text(error)));
                }
              },
              child: Text(label),
            ),
            TextButton(
              onPressed: () => Navigator.of(sheet).pop(),
              child: const Text('Agora não'),
            ),
          ] else
            FilledButton(
              onPressed: () => Navigator.of(sheet).pop(),
              child: const Text('Entendi'),
            ),
        ],
      ),
    );
  },
);
