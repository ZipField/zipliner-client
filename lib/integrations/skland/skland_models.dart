import 'package:zipliner_client/l10n/app_strings.dart';
import 'package:zipliner_client/shared/errors/service_error.dart';

/// 森空岛（国服）与 SKPort（国际服）使用不同的域名与 appCode。
enum SklandRegion {
  skland,
  skport;

  static SklandRegion parse(String? value) =>
      value?.trim().toLowerCase() == 'skport' ? skport : skland;

  bool get isSkport => this == skport;

  /// 显示名称；森空岛中文名随界面语言变化，SKPort 为固定品牌名。
  String label(AppStrings strings) => isSkport ? 'SKPort' : strings.sklandName;

  /// 与后端 `SklandService.ResolveRegionByServerId` 一致：只有服务器 `1` 属于国服。
  static SklandRegion fromServerId(String? serverId) =>
      (serverId == null || serverId.trim().isEmpty || serverId.trim() == '1')
      ? skland
      : skport;
}

/// `generate_cred_by_code` 的结果；`token` 用于请求签名。
class CredentialResult {
  const CredentialResult({
    required this.cred,
    required this.userId,
    required this.token,
  });

  final String cred;
  final String userId;
  final String token;
}

class RoleBinding {
  const RoleBinding({
    required this.serverId,
    required this.roleId,
    this.nickname,
    this.channelName,
    this.level,
  });

  final String serverId;
  final String roleId;
  final String? nickname;
  final String? channelName;
  final int? level;

  String get displayName {
    final name = (nickname == null || nickname!.trim().isEmpty)
        ? roleId
        : nickname!;
    return (channelName == null || channelName!.trim().isEmpty)
        ? name
        : '$channelName - $name';
  }
}

/// 一个 token 下的一个角色，`key` 用于在重连后恢复选择。
class RoleSession {
  const RoleSession({
    required this.tokenId,
    required this.region,
    this._credential,
    required this.binding,
    this.gameAccountId,
    this.strings = const AppStringsZh(),
  });

  final String tokenId;
  final SklandRegion region;
  final CredentialResult? _credential;
  final String? gameAccountId;

  /// 当前语言文案；用于本机没有保存直连凭据时的错误说明。
  final AppStrings strings;
  CredentialResult get credential =>
      _credential ??
      (throw SklandException(strings.roleMissingLocalCredential));
  final RoleBinding binding;

  String get key => '$tokenId:${binding.serverId}:${binding.roleId}';

  String get displayName => binding.displayName;
}

class PositionSnapshot {
  const PositionSnapshot(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;
}

class QrSession {
  const QrSession({required this.scanId, required this.scanUrl});

  final String scanId;
  final String scanUrl;
}

enum QrState { pendingScan, pendingConfirm, confirmed, error }

class QrStatus {
  const QrStatus(this.state, {this.message, this.token});

  final QrState state;
  final String? message;

  /// 状态为 [QrState.confirmed] 时已换取到的登录 token。
  final String? token;
}

/// 森空岛接口返回的业务错误，`message` 可直接展示给用户。
class SklandException implements Exception {
  /// [kind] 缺省时在构造处（错误产生边界）按原文分类一次：服务端原文是
  /// 未结构化输入，关键词匹配只发生在 [classifyServiceMessage] 一处；
  /// 已知结构化码的调用方（HTTP 401/403 等）显式传入，内部逻辑直接用类型。
  SklandException(this.message, {ServiceErrorKind? kind})
    : kind = kind ?? classifyServiceMessage(message);

  final String message;

  /// 报错分类；自动重连/刷新凭据/重新登录等内部逻辑据此触发。
  final ServiceErrorKind kind;

  @override
  String toString() => message;
}

class SklandNetworkException extends SklandException {
  SklandNetworkException(super.message) : super(kind: ServiceErrorKind.network);
}
