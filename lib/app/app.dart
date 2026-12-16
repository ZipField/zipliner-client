import 'app_scope.dart';

import 'package:zipliner_client/features/accounts/presentation/account_gate.dart';

import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:zipliner_client/app/app_info.dart';
import 'package:zipliner_client/app/app_services.dart';
import 'package:zipliner_client/app/app_theme.dart';

import 'package:zipliner_client/l10n/app_strings.dart';

class ZiplinerApp extends StatelessWidget {
  const ZiplinerApp({
    super.key,
    required this.framework,
    required this.services,
  });

  final TfFramework framework;
  final AppServices services;

  @override
  Widget build(BuildContext context) => AppScope(
    services: services,
    child: TfApp(
      framework: framework,
      title: AppInfo.name,
      home: const AccountGate(),
      localizationsDelegates: const [AppStringsDelegate()],
      // 未支持系统语言回退中文（与服务层同一口径），见
      // [ziplinerSupportedLocales]。
      supportedLocales: ziplinerSupportedLocales,
      builder: (context, child) => Theme(
        data: refineTheme(Theme.of(context)),
        child: child ?? const SizedBox.shrink(),
      ),
    ),
  );
}
