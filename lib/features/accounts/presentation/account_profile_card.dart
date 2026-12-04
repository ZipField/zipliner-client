import 'package:zipliner_client/app/app_scope.dart';
import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';

import 'package:zipliner_client/features/accounts/presentation/account_manager_page.dart';

class AccountProfileCard extends StatelessWidget {
  const AccountProfileCard({super.key});
  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final accounts = services.accounts;
    if (accounts == null) return const SizedBox.shrink();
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
                            title: '退出 Zipliner 登录？',
                            message: '退出会停止当前定位，并清除这个 Zipliner 账号在本机保存的直连凭据。只是想切换定位账号时，可以使用「账号管理」。',
                            confirmLabel: '退出登录',
                            cancelLabel: '取消',
                          );
                          if (confirmed &&
                              context.mounted &&
                              accounts.isCloud) {
                            await accounts.chooseMode(logout: true);
                          }
                        },
                  child: Text(accounts.isCloud ? '退出登录' : '登录 Zipliner'),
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
              child: const Text('账号管理'),
            ),
          ),
        ],
      ),
    );
  }
}
