import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'device_controller.dart';
import 'device_invites.dart';

/// Itens de "Notificações" nas configurações.
class PushSettingsTiles extends StatelessWidget {
  const PushSettingsTiles({super.key});

  static const _labels = {
    PushKind.due: ('Contas a vencer', 'Um resumo por dia, de manhã.'),
    PushKind.bank: (
      'Movimentos do banco',
      'Quando chegar algo novo para conferir.',
    ),
    PushKind.connection: (
      'Conexão com o banco',
      'Se parar de atualizar ou a autorização estiver para vencer.',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final device = context.watch<DeviceController>();
    final error = device.error;

    if (!device.pushSupported) {
      return ListTile(
        title: const Text('Indisponível neste navegador'),
        subtitle: Text(
          device.isIos && !device.installed
              ? 'No iPhone, adicione o Finance à Tela de Início e abra por lá.'
              : 'Abra o Finance no Chrome, Edge ou Safari atualizado.',
        ),
      );
    }

    return Column(
      children: [
        SwitchListTile.adaptive(
          value: device.enabled,
          onChanged: device.busy || (device.blocked && !device.enabled)
              ? null
              : (value) => value ? device.enable() : device.disable(),
          title: const Text('Receber neste aparelho'),
          subtitle: Text(
            device.blocked
                ? 'Bloqueadas. Libere nas configurações do aparelho ou do navegador.'
                : 'Chegam mesmo com o Finance fechado, sem mostrar valores.',
          ),
        ),
        if (device.enabled) ...[
          for (final MapEntry(key: kind, value: (title, subtitle))
              in _labels.entries)
            CheckboxListTile.adaptive(
              value: device.choices[kind],
              onChanged: device.busy
                  ? null
                  : (value) => device.choose(kind, value ?? false),
              title: Text(title),
              subtitle: Text(subtitle),
            ),
          ListTile(
            title: const Text('Enviar um teste'),
            trailing: const Icon(Icons.chevron_right_rounded),
            enabled: !device.busy,
            onTap: device.sendTest,
          ),
        ],
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
      ],
    );
  }
}

/// Atalho para instalar, enquanto o app ainda não está instalado.
class InstallSettingsTile extends StatelessWidget {
  const InstallSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final device = context.watch<DeviceController>();
    return ListTile(
      leading: Icon(
        Icons.add_to_home_screen_rounded,
        color: Theme.of(context).colorScheme.primary,
      ),
      title: const Text('Adicionar à tela inicial'),
      subtitle: const Text('Abra o Finance como um aplicativo.'),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => device.canInstall
          ? device.install()
          : showInstallInvite(context, device),
    );
  }
}
