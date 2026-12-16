import 'dart:io';

import 'package:tf_framework/tf_framework.dart';

import 'package:zipliner_client/app/app_info.dart';
import 'package:zipliner_client/shared/logging/app_log.dart';
import 'package:zipliner_client/app/app_services.dart';

/// 反馈问题时附带的诊断信息。只包含版本、系统、连接状态与日志，不包含 token、密码或手机号。
Future<String> buildDiagnostics(
  AppServices services,
  TfFramework framework,
) async {
  final monitor = services.monitor;
  final strings = services.strings;
  final accounts = await services.tokens.list();
  final lines = <String>[
    '${AppInfo.name} ${AppInfo.version}',
    strings.diagnosticsSystem(
      '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
    ),
    strings.diagnosticsLanguage(Platform.localeName),
    strings.diagnosticsComponentLibrary(
      framework.activeDesignSystem.displayName,
    ),
    strings.diagnosticsAccounts(accounts.length, monitor.failedAccounts.length),
    strings.diagnosticsStatus(monitor.status, monitor.isError),
    strings.diagnosticsSource(
      monitor.sourceLabel,
      monitor.phase.name,
      monitor.positionRevision,
    ),
    strings.diagnosticsLastCoordinate(
      monitor.positionReceivedAt?.toIso8601String(),
    ),
    if (monitor.problem != null)
      strings.diagnosticsProblem(monitor.problem!.title, monitor.problem!.raw),
    strings.diagnosticsConnection(
      monitor.isConnected,
      monitor.mapId,
      monitor.position != null,
    ),
    strings.diagnosticsRoleCount(monitor.roles.length),
    if (services.overlay != null)
      strings.diagnosticsOverlay(
        services.overlay!.active,
        services.overlay!.follow,
        services.overlay!.warning,
      ),
    strings.diagnosticsDataDirectory(services.dataDirectory),
    '',
    strings.diagnosticsRecentLogs,
    ...AppLog.instance.lines.reversed.take(60).toList().reversed,
  ];
  return lines.join('\n');
}
