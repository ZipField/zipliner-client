import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:zipliner_client/features/settings/application/update_checker.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

class PositionUpdateBanner extends StatelessWidget {
  const PositionUpdateBanner({super.key, required this.update});

  final UpdateInfo update;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    return TfCard(
      child: Row(
        children: [
          const Icon(Icons.new_releases_outlined),
          const SizedBox(width: 12),
          Expanded(child: Text(strings.updateBannerText(update.version))),
          const SizedBox(width: 12),
          TfButton(
            label: strings.goDownload,
            onPressed: () => launchUrl(Uri.parse(update.url)),
          ),
        ],
      ),
    );
  }
}

/// 第一次打开、还没有账号时的上手引导。
