import 'package:zipliner_client/app/app_scope.dart';
import 'package:flutter/material.dart';

import 'package:zipliner_client/features/accounts/presentation/login/login_page.dart';
import 'package:zipliner_client/integrations/skland/skland_models.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

import 'package:tf_framework/tf_framework.dart';

Future<bool> bindCloudAccount(
  BuildContext context, {
  String? accountId,
  SklandRegion region = SklandRegion.skland,
}) async {
  if (accountId != null) {
    try {
      final data = await AppScope.of(context).accounts!.api.get(
        '/api/account/game-accounts/reauthentication-target',
        query: {'gameAccountId': accountId},
        auth: true,
      );
      if (data is! Map || data['scopedReauthentication'] != true) {
        throw const FormatException();
      }
    } catch (_) {
      if (context.mounted) {
        showTfToast(
          context,
          AppStrings.of(context).serverReauthUnsupported,
          type: TfToastType.error,
        );
      }
      return false;
    }
    if (!context.mounted) return false;
  }
  final strings = AppStrings.of(context);
  final result = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => LoginPage(
        bindToCloud: true,
        reauthenticateAccountId: accountId,
        initialRegion: region,
        title: accountId == null
            ? strings.bindGameAccount
            : strings.reloginGameAccount,
      ),
    ),
  );
  return result == true;
}
