import 'package:zipliner_client/app/app_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zipliner_client/features/settings/application/update_checker.dart';

/// 检查更新；[silent] 为 true 时只在有新版本时提示。
Future<void> checkForUpdates(BuildContext context, {bool silent = true}) async {
  final updates = AppScope.of(context).updates;
  final info = await updates.check();
  if (!context.mounted) return;
  if (info == null) {
    if (!silent) showTfToast(context, updates.lastResult ?? '已是最新版本');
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
  try {
    final platform = defaultTargetPlatform;
    final download = info.downloads[platform];
    final instructions = switch (platform) {
      TargetPlatform.android => '下载并打开 APK，按系统提示更新。',
      TargetPlatform.windows => '退出客户端后，将 Windows 压缩包解压到原程序目录。',
      TargetPlatform.linux => '退出客户端后，解压 Linux 压缩包并运行新版客户端。',
      _ => '打开发布页查看可用的安装包。',
    };
    final open = await showTfConfirm(
      context,
      title: '发现新版本 ${info.version}',
      message: '当前版本 ${updates.currentVersion}。$instructions',
      confirmLabel: download == null ? '打开发布页' : '下载安装包',
      cancelLabel: '以后再说',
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
      title: '无法打开下载链接',
      message: '可复制链接后在浏览器中打开。',
      confirmLabel: '复制链接',
      cancelLabel: '关闭',
    );
    if (copy && context.mounted) {
      try {
        await Clipboard.setData(ClipboardData(text: url));
        if (context.mounted) showTfToast(context, '已复制下载链接');
      } catch (_) {
        if (context.mounted) {
          await showTfAlert(context, title: '下载链接', message: url);
        }
      }
    }
  } finally {
    updates.promptOpen = false;
  }
}
