import 'package:zipliner_client/app/app_scope.dart';

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zipliner_client/app/app_info.dart';
import 'package:zipliner_client/app/diagnostics.dart';
import 'package:zipliner_client/features/settings/presentation/help_page.dart';
import 'package:zipliner_client/features/maps/presentation/map_configuration_page.dart';
import 'package:zipliner_client/app/app_preferences.dart';

import 'package:zipliner_client/features/settings/presentation/update_prompt.dart';
import 'package:zipliner_client/platform/desktop/open_data_folder.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

List<TfSettingsSection> appSettings(BuildContext context) {
  final services = AppScope.of(context);
  final framework = TfFramework.of(context);
  final strings = AppStrings.of(context);
  final desktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
  return [
    if (desktop)
      TfSettingsSection(
        title: strings.settingsOverlaySection,
        footer: strings.settingsOverlayFooter,
        settings: [
          TfChoiceSetting<double>(
            key: AppPreferences.overlayScale,
            title: strings.overlaySize,
            options: [
              TfChoice(1.0, strings.sizeSmall),
              TfChoice(1.2, strings.sizeMedium),
              TfChoice(1.4, strings.sizeLarge),
            ],
          ),
          TfChoiceSetting<int>(
            key: AppPreferences.overlayDecimals,
            title: strings.decimalsSetting,
            options: [
              TfChoice(0, strings.decimalsInteger),
              TfChoice(3, strings.decimalsDigits(3)),
              TfChoice(5, strings.decimalsDigits(5)),
            ],
          ),
        ],
      ),
    if (Platform.isAndroid)
      TfSettingsSection(
        title: strings.settingsCoordinatesSection,
        settings: [
          TfToggleSetting(
            key: AppPreferences.keepScreenOn,
            title: strings.keepScreenOn,
            subtitle: strings.keepScreenOnSubtitle,
            icon: Icons.light_mode_outlined,
          ),
        ],
      ),
    TfSettingsSection(
      title: strings.helpAndAbout,
      footer: strings.helpAndAboutFooter,
      settings: [
        TfNavigationSetting(
          title: strings.mapNamesAndHeights,
          icon: Icons.map_outlined,
          builder: (_) => const MapConfigurationPage(),
        ),
        TfNavigationSetting(
          title: strings.helpTitle,
          icon: Icons.help_outline,
          builder: (_) => const HelpPage(),
        ),
        TfActionSetting(
          title: strings.checkForUpdates,
          subtitle:
              services.updates.lastResult ??
              strings.currentVersion(AppInfo.version),
          icon: Icons.system_update_alt,
          onTap: (context) => checkForUpdates(context, silent: false),
        ),
        if (desktop)
          TfActionSetting(
            title: strings.openDataFolder,
            subtitle: services.dataDirectory,
            icon: Icons.folder_open_outlined,
            onTap: (context) => openDataFolder(context, services.dataDirectory),
          ),
        TfActionSetting(
          title: strings.copyDiagnostics,
          subtitle: strings.copyDiagnosticsSubtitle,
          icon: Icons.content_paste_go,
          onTap: (context) async {
            final text = await buildDiagnostics(services, framework);
            await Clipboard.setData(ClipboardData(text: text));
            if (context.mounted) {
              showTfToast(
                context,
                AppStrings.of(context).diagnosticsCopied,
                type: TfToastType.success,
              );
            }
          },
        ),
        TfActionSetting(
          title: strings.reportIssue,
          subtitle: AppInfo.issuesPage,
          icon: Icons.bug_report_outlined,
          onTap: (_) => launchUrl(Uri.parse(AppInfo.issuesPage)),
        ),
        TfActionSetting(
          title: strings.projectHomepage,
          subtitle: AppInfo.homepage,
          icon: Icons.code,
          onTap: (_) => launchUrl(Uri.parse(AppInfo.homepage)),
        ),
        TfInfoSetting(
          title: strings.versionLabel,
          value: AppInfo.version,
          icon: Icons.info_outline,
        ),
      ],
    ),
  ];
}
