import 'package:zipliner_client/app/app_scope.dart';
import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:zipliner_client/features/accounts/application/game_account_login_client.dart';
import 'package:zipliner_client/integrations/skland/skland_models.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

import 'package:zipliner_client/features/accounts/models/login_result.dart';
import 'package:zipliner_client/features/accounts/presentation/login/qr_login.dart';
import 'package:zipliner_client/features/accounts/presentation/login/phone_code_login.dart';
import 'package:zipliner_client/features/accounts/presentation/login/skport_login.dart';

enum _Method {
  qr(Icons.qr_code_2),
  code(Icons.sms_outlined),
  skport(Icons.public);

  const _Method(this.icon);

  final IconData icon;

  String label(AppStrings strings) => switch (this) {
    _Method.qr => strings.methodQr,
    _Method.code => strings.methodCode,
    _Method.skport => 'SKPort',
  };
}

/// 登录森空岛 / SKPort 获取账号凭据，对应原工具的 `LoginWindow`。
class LoginPage extends StatefulWidget {
  const LoginPage({
    super.key,
    this.initialRegion = SklandRegion.skland,
    this.bindToCloud = false,
    this.reauthenticateAccountId,
    this.title,
  });

  final bool bindToCloud;
  final String? reauthenticateAccountId;
  final SklandRegion initialRegion;
  final String? title;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late _Method _method = widget.initialRegion.isSkport
      ? _Method.skport
      : _Method.qr;

  void _done(String? token, SklandRegion region) {
    if (widget.bindToCloud) {
      Navigator.of(context).pop<bool>(true);
      return;
    }
    final trimmed = token?.trim() ?? '';
    if (trimmed.isEmpty) {
      throw SklandException(AppStrings.of(context).loginFailed);
    }
    Navigator.of(context).pop<LoginResult>((token: trimmed, region: region));
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final login = GameAccountLoginClient(
      AppScope.of(context),
      cloud: widget.bindToCloud,
      reauthenticateAccountId: widget.reauthenticateAccountId,
    );
    return TfScaffold(
      title: widget.title ?? strings.loginDefaultTitle,
      body: TfListView(
        maxWidth: 480,
        children: [
          Text(
            strings.loginMethodHint,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          TfSegmentedControl<_Method>(
            segments: [
              for (final m in _Method.values)
                TfSegment(value: m, label: m.label(strings), icon: m.icon),
            ],
            selected: _method,
            onChanged: (m) => setState(() => _method = m),
          ),
          switch (_method) {
            _Method.qr => QrLogin(
              client: login,
              onToken: (t) => _done(t, SklandRegion.skland),
            ),
            _Method.code => PhoneCodeLogin(
              client: login,
              onToken: (t) => _done(t, SklandRegion.skland),
            ),
            _Method.skport => SkportLogin(
              key: const ValueKey('skport'),
              client: login,
              onToken: (t) => _done(t, SklandRegion.skport),
            ),
          },
          Text(
            widget.bindToCloud ? strings.bindHint : strings.localLoginHint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
