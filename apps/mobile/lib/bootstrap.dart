import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import 'app.dart';
import 'core/api_client.dart';
import 'core/token_storage.dart';
import 'features/accounts/accounts_repository.dart';
import 'features/accounts/last_used_account.dart';
import 'features/accounts/opening_adjustments.dart';
import 'features/agreements/agreements_repository.dart';
import 'features/agreements/receipt_attempts.dart';
import 'features/alerts/alerts_repository.dart';
import 'features/auth/auth_repository.dart';
import 'features/auth/session_controller.dart';
import 'features/categories/categories_repository.dart';
import 'features/device/device_bridge.dart';
import 'features/device/device_controller.dart';
import 'features/payables/payable_creations.dart';
import 'features/payables/payables_repository.dart';
import 'features/settings/preferences_controller.dart';
import 'features/statement/statement_repository.dart';
import 'features/summary/summary.dart';

/// Monta as dependências do app; os testes trocam cliente HTTP e armazenamento.
Widget buildApp({
  required String baseUrl,
  required SessionStorage storage,
  http.Client? client,
  ({String email, String token})? recoveryLink,
  String? inviteEmail,
  DeviceBridge? device,
  Duration? idleLimit,
  DateTime Function() now = DateTime.now,
}) {
  final api = ApiClient(baseUrl: baseUrl, client: client);
  return MultiProvider(
    providers: [
      Provider.value(value: api),
      Provider(create: (_) => AccountsRepository(api)),
      Provider(create: (_) => CategoriesRepository(api)),
      Provider(create: (_) => LastUsedAccount(storage)),
      Provider(
        create: (context) => OpeningAdjustments(
          repository: context.read<AccountsRepository>(),
          storage: storage,
        ),
      ),
      Provider(create: (_) => AgreementsRepository(api)),
      Provider(create: (_) => StatementRepository(api)),
      Provider(create: (_) => PayablesRepository(api)),
      Provider(
        create: (context) => PayableCreations(
          repository: context.read<PayablesRepository>(),
          storage: storage,
        ),
      ),
      Provider(
        create: (context) => ReceiptAttempts(
          repository: context.read<AgreementsRepository>(),
          storage: storage,
          payables: context.read<PayablesRepository>(),
        ),
      ),
      Provider(create: (_) => SummaryRepository(api)),
      Provider(create: (_) => AlertsRepository(api)),
      ChangeNotifierProvider(
        create: (_) => PreferencesController(storage: storage)..load(),
      ),
      ChangeNotifierProvider(
        create: (_) => DeviceController(
          api: api,
          storage: storage,
          bridge: device ?? DeviceBridge(),
        )..listen(),
      ),
      ChangeNotifierProvider(
        create: (context) {
          final preferences = context.read<PreferencesController>();
          final session = SessionController(
            api: api,
            auth: AuthRepository(api),
            storage: storage,
            beforeLogout: context.read<DeviceController>().detach,
            now: now,
            idleLimit:
                idleLimit ?? _idleLimit(context.read<DeviceController>()),
          )..restore();
          session.addListener(() {
            if (session.status == SessionStatus.signedOut) {
              preferences.resetSessionPrivacy();
            }
          });
          return session;
        },
      ),
    ],
    child: FinanceApp(recoveryLink: recoveryLink, inviteEmail: inviteEmail),
  );
}

/// Só o navegador sai sozinho; o app instalado no celular fica conectado.
Duration? _idleLimit(DeviceController device) =>
    kIsWeb && !(device.isMobile && device.installed)
    ? const Duration(minutes: 30)
    : null;
