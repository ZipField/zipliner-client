import 'package:zipliner_client/app/app_scope.dart';
import 'package:zipliner_client/features/position/presentation/position_account_actions.dart';
import 'package:zipliner_client/features/accounts/presentation/local_account_actions.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:tf_framework/tf_framework.dart';
import 'package:zipliner_client/features/position/models/friendly_error.dart';
import 'package:zipliner_client/features/position/application/position_monitor.dart';
import 'package:zipliner_client/shared/widgets/section_body.dart';

import 'package:zipliner_client/features/position/presentation/position_ui_actions.dart';
import 'package:zipliner_client/features/position/presentation/coordinate_readout.dart';
import 'package:zipliner_client/l10n/app_strings.dart';

class PositionStatusSection extends StatelessWidget {
  const PositionStatusSection({super.key, required this.monitor});

  final PositionMonitor monitor;

  Future<void> _chooseRole(BuildContext context) async {
    final strings = AppStrings.of(context);
    final key = await showTfActionSheet<String>(
      context,
      title: strings.switchRole,
      actions: [
        for (final role in monitor.roles)
          TfSheetAction(
            label: strings.roleWithServer(
              role.displayName,
              role.binding.serverId,
            ),
            value: role.key,
            icon: role.key == monitor.activeRole?.key
                ? Icons.check
                : Icons.person_outline,
          ),
      ],
    );
    if (key != null) unawaited(monitor.switchRole(key));
  }

  Future<void> _agreePolicy(BuildContext context) async {
    final strings = AppStrings.of(context);
    final ok = await showTfConfirm(
      context,
      title: strings.agreePolicyTitle,
      message: strings.agreePolicyMessage,
      confirmLabel: strings.agreeAndConnect,
    );
    if (ok) unawaited(monitor.agreePolicyAndConnect());
  }

  Future<void> _fix(BuildContext context, FixAction action) async {
    switch (action) {
      case FixAction.login:
        await addPositionAccount(context);
      case FixAction.relogin:
        final failed = monitor.failedAccounts.keys.toSet();
        final accounts = await AppScope.of(context).tokens.list();
        final target = accounts.where((a) => failed.contains(a.id)).toList();
        if (!context.mounted) return;
        // 只有一个失效账号时直接打开重新登录，多个时让用户在账号管理里选择。
        target.length == 1
            ? await reloginAccount(context, target.single)
            : openPositionAccounts(context);
      case FixAction.agreePolicy:
        await _agreePolicy(context);
      case FixAction.reconnect:
        await monitor.reconnect();
    }
  }

  static String _fixLabel(FixAction action, AppStrings strings) =>
      switch (action) {
        FixAction.login => strings.fixLogin,
        FixAction.relogin => strings.fixRelogin,
        FixAction.agreePolicy => strings.agreeAndConnect,
        FixAction.reconnect => strings.fixReconnect,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final strings = AppStrings.of(context);
    final role = monitor.activeRole;
    final problem = monitor.problem;
    final retryIn = monitor.retryInSeconds;
    final (icon, color) = monitor.isError
        ? (Icons.error_outline, scheme.error)
        : monitor.isConnected
        ? (Icons.check_circle, Colors.green)
        : (Icons.radio_button_unchecked, scheme.onSurfaceVariant);

    final title =
        problem?.title ??
        (monitor.status.isEmpty ? strings.statusConnecting : monitor.status);
    final subtitle = [
      if (retryIn != null) strings.autoReconnectIn(retryIn),
      ?monitor.warning,
    ].join('\n');

    return TfSection(
      title: strings.sectionStatus,
      children: [
        TfListTile(
          leading: monitor.isConnecting
              ? const TfProgress.circular()
              : Icon(icon, color: color),
          title: Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(title),
              if (monitor.syncedToWebsite)
                Text(
                  strings.syncedToWebsite,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          trailing: TfButton.text(
            label: strings.fixReconnect,
            onPressed: monitor.isConnecting ? null : monitor.reconnect,
          ),
          subtitle: subtitle.isEmpty
              ? null
              : Text(
                  subtitle,
                  style: TextStyle(
                    color: monitor.warning != null ? scheme.error : null,
                  ),
                ),
        ),
        if (problem?.hint != null)
          SectionBody(
            child: TfBanner(
              type: problem!.retryable ? TfToastType.info : TfToastType.warning,
              message: problem.hint!,
            ),
          ),
        CoordinateReadout(monitor: monitor),
        TfListTile(
          leading: const Icon(Icons.person_outline),
          title: Text(strings.sectionRoles),
          subtitle: Text(
            role == null
                ? strings.notSelected
                : strings.roleServerLine(
                    role.displayName,
                    role.binding.serverId,
                  ),
          ),
          trailing: monitor.roles.length > 1
              ? const Icon(Icons.chevron_right)
              : null,
          onTap: monitor.roles.length > 1 && !monitor.isConnecting
              ? () => _chooseRole(context)
              : null,
        ),
        TfListTile(
          leading: const Icon(Icons.map_outlined),
          title: Text(strings.sectionMap),
          subtitle: Text(
            AppScope.of(context).mapNames.label(monitor.mapId, monitor.levelId),
            style: theme.textTheme.bodyMedium,
          ),
        ),
        if (!monitor.hasTokens ||
            (problem?.action != null && problem!.action != FixAction.reconnect))
          SectionBody(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!monitor.hasTokens)
                  TfButton(
                    label: strings.fixLogin,
                    icon: Icons.login,
                    onPressed: () => addPositionAccount(context),
                  )
                else if (problem?.action != null &&
                    problem!.action != FixAction.reconnect)
                  TfButton(
                    label: _fixLabel(problem.action!, strings),
                    onPressed: () => _fix(context, problem.action!),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
