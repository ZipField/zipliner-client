import 'package:flutter/material.dart';

import 'package:zipliner_client/features/accounts/presentation/game_accounts_panel.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

class AccountManagerPage extends StatelessWidget {
  const AccountManagerPage({super.key, this.localOnly = false});
  final bool localOnly;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppStrings.of(context).accountManagerTitle)),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: GameAccountsPanel(localOnly: localOnly),
        ),
      ),
    ),
  );
}
