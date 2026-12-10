import 'package:zipliner_client/app/app_scope.dart';
import 'package:zipliner_client/features/accounts/presentation/account_profile_card.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';

import 'package:zipliner_client/features/position/presentation/position_update_banner.dart';
import 'package:zipliner_client/features/position/presentation/position_welcome_card.dart';
import 'package:zipliner_client/features/position/presentation/position_status_section.dart';
import 'package:zipliner_client/features/overlay/overlay_section.dart';

/// 显示连接状态、实时坐标和坐标窗设置。
class PositionPage extends StatelessWidget {
  const PositionPage({super.key});

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    unawaited(services.mapNames.load());
    final prefs = TfFramework.of(context).preferences;
    final overlay = services.overlay;
    return ListenableBuilder(
      listenable: Listenable.merge([
        services.monitor,
        ?services.accounts,
        services.mapNames,
        services.relay,
        prefs,
        services.updates,
        ?overlay,
      ]),
      builder: (context, _) {
        final update = services.updates.available;
        return TfListView(
          children: [
            const AccountProfileCard(),
            if (update != null) PositionUpdateBanner(update: update),
            if (services.monitor.hasTokens)
              PositionStatusSection(monitor: services.monitor)
            else
              PositionWelcomeCard(cloud: services.accounts?.isCloud == true),
            if (overlay != null) OverlaySection(overlay: overlay, prefs: prefs),
          ],
        );
      },
    );
  }
}
