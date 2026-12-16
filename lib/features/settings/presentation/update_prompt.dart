import 'package:zipliner_client/app/app_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zipliner_client/features/settings/application/update_checker.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

/// 检查更新；[silent] 为 true 时只在有新版本时提示。
Future<void> checkForUpdates(BuildContext context, {bool silent = true}) async {
  final updates = AppScope.of(context).updates;
  final info = await updates.check();
  if (!context.mounted) return;
  if (info == null) {
    if (!silent) {
      showTfToast(
        context,
        updates.lastResult ?? AppStrings.of(context).upToDate,
      );
    }
    return;
  }
  await presentUpdatePrompt(context, info, automatic: silent);
}

Future<void> presentUpdatePrompt(
  BuildContext context,
  UpdateInfo info, {
  bool automatic = false,
}) async {
  final services = AppScope.of(context);
  final updates = services.updates;
  if (updates.promptOpen ||
      (automatic &&
          (updates.lastPromptedVersion == info.version ||
              services.overlay?.active == true))) {
    return;
  }
  updates.promptOpen = true;
  updates.lastPromptedVersion = info.version;
  final strings = AppStrings.of(context);
  try {
    final platform = defaultTargetPlatform;
    final download = info.downloads[platform];
    final instructions = switch (platform) {
      TargetPlatform.android => strings.updateInstructionsAndroid,
      TargetPlatform.windows => strings.updateInstructionsWindows,
      TargetPlatform.linux => strings.updateInstructionsLinux,
      _ => strings.updateInstructionsOther,
    };
    final open = await showTfConfirm(
      context,
      title: strings.newVersionTitle(info.version),
      message: strings.newVersionMessage(updates.currentVersion, instructions),
      confirmLabel: download == null
          ? strings.openReleasesPage
          : strings.downloadPackage,
      cancelLabel: strings.later,
    );
    if (!open || !context.mounted) return;
    final url = download ?? info.url;
    try {
      if (await launchUrl(
        Uri.parse(url),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    if (!context.mounted) return;
    final copy = await showTfConfirm(
      context,
      title: strings.cannotOpenLinkTitle,
      message: strings.cannotOpenLinkMessage,
      confirmLabel: strings.copyLink,
      cancelLabel: strings.close,
    );
    if (copy && context.mounted) {
      try {
        await Clipboard.setData(ClipboardData(text: url));
        if (context.mounted) showTfToast(context, strings.linkCopied);
      } catch (_) {
        if (context.mounted) {
          await showTfAlert(
            context,
            title: strings.downloadLinkTitle,
            message: url,
          );
        }
      }
    }
  } finally {
    updates.promptOpen = false;
  }
}
