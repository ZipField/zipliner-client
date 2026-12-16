/// 外部服务报错的统一分类。
///
/// 分类在错误产生处（api/client 层）判定一次：结构化信息（HTTP 状态码、
/// 服务端错误码）优先；未结构化的服务端原文在进入应用的边界上按关键词
/// 匹配一次（见 [classifyServiceMessage]）。内部逻辑（自动重连、刷新凭据、
/// 重新登录提示）直接使用类型，不再在多处重复关键词匹配。
enum ServiceErrorKind {
  /// 凭据被拒 / 登录失效：触发刷新角色凭据或重新登录提示。
  auth,

  /// 网络层失败（超时、无法连接、5xx）。
  network,

  /// 服务端政策类失败（如位置同步政策）。
  policy,

  /// 其余失败；是否自动重连由展示层分类（`FriendlyError`）决定。
  unknown,
}

bool _has(String raw, String keyword) => raw.toLowerCase().contains(keyword);

/// 鉴权被拒的原文关键词（中英文，服务端报错语言跟随请求语言）。
///
/// 位置 socket 的鉴权拒绝与账号登录失效共用这组词；注意 socket 拒绝只
/// 说明这一把凭据失效，不作为 Zipliner / 游戏账号登录过期的证据。
bool hasCredentialRejectionText(String raw) =>
    _has(raw, '鉴权信息无效') ||
    _has(raw, 'invalid credential') ||
    _has(raw, 'unauthorized');

/// 位置 socket 的凭据被拒判定：错误码优先，再退回中英文关键词。
bool isCredentialRejection(String raw) =>
    raw.contains('code=10002') ||
    raw.contains('code="10002"') ||
    hasCredentialRejectionText(raw);

/// 账号登录失效类失败的原文关键词（token 过期/无效、401/403、要求重新登录）。
bool hasLoginExpiredText(String raw) =>
    _has(raw, 'token 无效') ||
    _has(raw, 'token invalid') ||
    _has(raw, 'invalid token') ||
    _has(raw, '已过期') ||
    _has(raw, 'expired') ||
    _has(raw, '失效') ||
    hasCredentialRejectionText(raw) ||
    _has(raw, 'not logged in') ||
    _has(raw, 'login expired') ||
    _has(raw, 'session expired') ||
    _has(raw, 'code=10002') ||
    _has(raw, '请重新登录') ||
    _has(raw, 'please sign in') ||
    _has(raw, 'sign in again') ||
    _has(raw, '请求失败: 401') ||
    _has(raw, 'request failed: 401') ||
    _has(raw, '请求失败: 403') ||
    _has(raw, 'request failed: 403');

/// 位置同步政策类失败的原文关键词。
bool hasPolicyText(String raw) =>
    _has(raw, '位置同步政策') ||
    _has(raw, 'position policy') ||
    _has(raw, 'position-sharing');

/// 网络层失败的原文关键词。
bool hasNetworkText(String raw) =>
    _has(raw, '无法连接') ||
    _has(raw, 'could not connect') ||
    _has(raw, 'unable to connect') ||
    _has(raw, '超时') ||
    _has(raw, 'timed out') ||
    _has(raw, 'timeout') ||
    _has(raw, '网络') ||
    _has(raw, 'network') ||
    _has(raw, '请求失败: 5') ||
    _has(raw, 'request failed: 5') ||
    _has(raw, 'connection');

/// 把未结构化的服务端原文分类一次（关键词匹配只发生在这里与
/// [classifySocketCloseReason] 两处边界）。
///
/// 鉴权判定 = 登录失效词表 ∪ 凭据被拒，与原来的“重新登录补救动作 ∪
/// socket 鉴权拒绝”重连/重登触发条件逐词一致。
ServiceErrorKind classifyServiceMessage(String raw) {
  if (hasLoginExpiredText(raw) || isCredentialRejection(raw)) {
    return ServiceErrorKind.auth;
  }
  if (hasPolicyText(raw)) return ServiceErrorKind.policy;
  if (hasNetworkText(raw)) return ServiceErrorKind.network;
  return ServiceErrorKind.unknown;
}

/// 位置 socket 断开原因的分类（外部原因进入监控器的边界）：
/// 只有凭据被拒才算鉴权失败（刷新角色凭据并保持自动重试）；其余原因
/// 是否自动重连由展示层分类决定，不在这里扩大重登触发面。
ServiceErrorKind classifySocketCloseReason(String raw) =>
    isCredentialRejection(raw)
    ? ServiceErrorKind.auth
    : ServiceErrorKind.unknown;
