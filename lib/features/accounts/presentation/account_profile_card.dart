import 'package:zipliner_client/app/app_scope.dart';
import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';

import 'package:zipliner_client/features/accounts/presentation/account_manager_page.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

class AccountProfileCard extends StatelessWidget {
  const AccountProfileCard({super.key});
  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final accounts = services.accounts;
    if (accounts == null) return const SizedBox.shrink();
    final strings = AppStrings.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([accounts, services.monitor]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: ListTile(
                leading: const Icon(Icons.account_circle_outlined),
                title: Text(accounts.title),
                subtitle: Text(accounts.credentialSourceLabel),
                trailing: TextButton(
                  onPressed: accounts.busy
                      ? null
                      : () async {
                          if (!accounts.isCloud) {
                            await accounts.chooseMode();
                            return;
                          }
                          final confirmed = await showTfConfirm(
                            context,
                            title: strings.signOutZiplinerConfirmTitle,
                            message: strings.signOutZiplinerConfirmMessage,
                            confirmLabel: strings.signOut,
                            cancelLabel: strings.cancel,
                          );
                          if (confirmed &&
                              context.mounted &&
                              accounts.isCloud) {
                            await accounts.chooseMode(logout: true);
                          }
                        },
                  child: Text(
                    accounts.isCloud ? strings.signOut : strings.signInZipliner,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AccountManagerPage()),
              ),
              child: Text(strings.accountManagerTitle),
            ),
          ),
        ],
      ),
    );
  }
}
