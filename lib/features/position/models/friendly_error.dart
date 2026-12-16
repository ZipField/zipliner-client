import 'package:zipliner_client/l10n/app_strings.dart';
import 'package:zipliner_client/shared/errors/service_error.dart';

/// 出错后可以一键执行的补救操作。
enum FixAction { login, relogin, agreePolicy, reconnect }

/// 把森空岛 / 连接层的原始报错翻译成普通用户看得懂的说明。
///
/// 服务端报错的语言跟随界面语言（`X-Language` / `sk-language`），因此分类
/// 先按错误码和英文关键词匹配，再退回中文关键词。关键词表与错误产生处
/// （api/client 层）的分类共用一份定义（`service_error.dart`），这里只负责
/// 展示层补救动作与提示文案，不再承担重连/重登的触发判定。
class FriendlyError {
  const FriendlyError({
    required this.title,
    this.hint,
    this.action,
    this.retryable = false,
    this.retryDelay,
    required this.raw,
  });

  final String title;
  final String? hint;
  final FixAction? action;

  /// 可以自动重连（网络抖动、角色暂时不在线等）。
  final bool retryable;

  /// 固定的重试间隔；为空时按退避表递增。
  final Duration? retryDelay;

  /// 原始消息，放进诊断信息便于排查。
  final String raw;

  static FriendlyError explain(
    String raw, [
    AppStrings strings = const AppStringsZh(),
  ]) {
    final text = raw.toLowerCase();
    bool has(String s) => text.contains(s.toLowerCase());

    // Keep public upstream messages visible. A position-socket auth rejection
    // is not evidence that the user's Zipliner or game-account login expired.
    // The "closed the connection" prefix is produced by this app in the UI
    // language, so both shapes are recognized; the code is language-neutral.
    final socketError = RegExp(
      r'^(?:服务器关闭连接|server closed the connection)\s*'
      r'(?:（code="?(\d+)"?）|\(code="?(\d+)"?\))?\s*[：:]\s*(.*)$',
      dotAll: true,
      caseSensitive: false,
    ).firstMatch(raw);
    final upstreamPrefix = RegExp(r'^(森空岛|SKPort)(（(\d+)）)?：').firstMatch(raw);
    final code = int.tryParse(
      socketError?.group(1) ??
          socketError?.group(2) ??
          upstreamPrefix?.group(3) ??
          '',
    );
    if (socketError != null || upstreamPrefix != null) {
      final message =
          (socketError?.group(3) ?? raw.substring(upstreamPrefix!.end)).trim();
      if (code == 10003 || message.toLowerCase() == 'kick') {
        return FriendlyError(
          title: message.isEmpty || message.toLowerCase() == 'kick'
              ? strings.feSessionTakenOver
              : message,
          hint: strings.feSessionTakenOverHint,
          action: FixAction.reconnect,
          raw: raw,
        );
      }
      final connectionAuthFailed =
          code == 10002 || hasCredentialRejectionText(raw);
      return FriendlyError(
        title: message.isEmpty || message == strings.feNoMessage
            ? strings.feConnectionClosedByServer
            : message,
        hint: code == 19001
            ? strings.feConfirmLoggedInHint
            : connectionAuthFailed
            ? strings.feReconnectOrReloginHint
            : null,
        action: FixAction.reconnect,
        retryable: !connectionAuthFailed,
        retryDelay: connectionAuthFailed ? null : const Duration(seconds: 30),
        raw: raw,
      );
    }
    if (has('10003') && has('kick')) {
      return FriendlyError(
        title: strings.feSessionTakenOverTitle,
        hint: strings.feSessionTakenOverLongHint,
        action: FixAction.reconnect,
        raw: raw,
      );
    }

    if (has('未找到终末地角色') ||
        has('no endfield') ||
        has('endfield role') ||
        has('endfield character')) {
      return FriendlyError(
        title: strings.feNoEndfieldRolesTitle,
        hint: strings.feNoEndfieldRolesHint,
        action: FixAction.reconnect,
        raw: raw,
      );
    }
    if (hasPolicyText(raw)) {
      return FriendlyError(
        title: strings.fePolicyTitle,
        hint: strings.fePolicyHint,
        action: FixAction.agreePolicy,
        raw: raw,
      );
    }
    if (hasLoginExpiredText(raw)) {
      return FriendlyError(
        title: strings.feLoginExpiredTitle,
        hint: strings.feLoginExpiredHint,
        action: FixAction.relogin,
        raw: raw,
      );
    }
    if (has('角色不在线') ||
        has('player offline') ||
        has('role offline') ||
        has('30 秒未收到定位坐标') ||
        has('no position coordinates') ||
        has('no coordinates')) {
      return FriendlyError(
        title: strings.feNoCoordinatesTitle,
        hint: strings.feNoCoordinatesHint,
        retryable: true,
        retryDelay: const Duration(seconds: 15),
        raw: raw,
      );
    }
    if (hasNetworkText(raw)) {
      return FriendlyError(
        title: strings.feNetworkTitle,
        hint: strings.feNetworkHint,
        retryable: true,
        raw: raw,
      );
    }
    if (has('websocket') ||
        has('连接已断开') ||
        has('disconnected') ||
        has('连接中断') ||
        has('connection interrupted') ||
        has('定位服务暂时不可用') ||
        has('position service is temporarily unavailable') ||
        has('服务器关闭连接') ||
        has('closed the connection') ||
        has('无效的') ||
        has('invalid')) {
      return FriendlyError(
        title: strings.feConnectionInterrupted,
        hint: strings.feConnectionInterruptedHint,
        retryable: true,
        raw: raw,
      );
    }
    return FriendlyError(title: raw, action: FixAction.reconnect, raw: raw);
  }
}
